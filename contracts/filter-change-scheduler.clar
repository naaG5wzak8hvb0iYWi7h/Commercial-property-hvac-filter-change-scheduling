
;; title: filter-change-scheduler
;; version: 1.0.0
;; summary: Track filter installation dates, schedule replacements, coordinate service, monitor air quality, and optimize system efficiency
;; description: Building maintenance platform tracking filter lifecycles, scheduling replacements, and optimizing indoor air quality

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-property-not-found (err u102))
(define-constant err-filter-not-found (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-invalid-date (err u106))
(define-constant err-technician-not-authorized (err u107))

;; Filter status constants
(define-constant status-new u1)
(define-constant status-active u2)
(define-constant status-needs-replacement u3)
(define-constant status-replaced u4)

;; data vars
(define-data-var property-nonce uint u0)
(define-data-var filter-nonce uint u0)
(define-data-var service-nonce uint u0)
(define-data-var air-quality-nonce uint u0)

;; data maps
(define-map properties
  uint
  {
    owner: principal,
    location: (string-ascii 100),
    hvac-capacity: uint,
    filter-count: uint,
    registered-at: uint
  }
)

(define-map filters
  uint
  {
    property-id: uint,
    filter-type: (string-ascii 50),
    installation-date: uint,
    scheduled-replacement: uint,
    last-replacement: uint,
    status: uint,
    efficiency-rating: uint,
    cost: uint
  }
)

(define-map service-records
  uint
  {
    filter-id: uint,
    technician: principal,
    service-date: uint,
    work-performed: (string-ascii 200),
    air-quality-before: uint,
    air-quality-after: uint,
    system-efficiency: uint
  }
)

(define-map air-quality-logs
  uint
  {
    property-id: uint,
    measurement-date: uint,
    particulate-level: uint,
    air-flow-rate: uint,
    temperature: uint,
    humidity: uint
  }
)

(define-map authorized-technicians principal bool)
(define-map property-managers uint principal)

;; Authorization functions
(define-public (authorize-technician (technician principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-technicians technician true))
  )
)

(define-public (revoke-technician (technician principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-delete authorized-technicians technician))
  )
)

;; Property management functions
(define-public (register-property (location (string-ascii 100)) (hvac-capacity uint))
  (let
    (
      (property-id (+ (var-get property-nonce) u1))
    )
    (map-set properties property-id {
      owner: tx-sender,
      location: location,
      hvac-capacity: hvac-capacity,
      filter-count: u0,
      registered-at: block-height
    })
    (map-set property-managers property-id tx-sender)
    (var-set property-nonce property-id)
    (ok property-id)
  )
)

(define-public (update-property-manager (property-id uint) (new-manager principal))
  (let
    (
      (property (unwrap! (map-get? properties property-id) err-property-not-found))
    )
    (asserts! (is-eq tx-sender (get owner property)) err-not-authorized)
    (ok (map-set property-managers property-id new-manager))
  )
)

;; Filter management functions
(define-public (install-filter 
    (property-id uint) 
    (filter-type (string-ascii 50))
    (scheduled-replacement uint)
    (cost uint))
  (let
    (
      (filter-id (+ (var-get filter-nonce) u1))
      (property (unwrap! (map-get? properties property-id) err-property-not-found))
      (manager (unwrap! (map-get? property-managers property-id) err-not-authorized))
    )
    (asserts! (is-eq tx-sender manager) err-not-authorized)
    (asserts! (> scheduled-replacement block-height) err-invalid-date)
    
    (map-set filters filter-id {
      property-id: property-id,
      filter-type: filter-type,
      installation-date: block-height,
      scheduled-replacement: scheduled-replacement,
      last-replacement: block-height,
      status: status-active,
      efficiency-rating: u100,
      cost: cost
    })
    
    (map-set properties property-id
      (merge property { filter-count: (+ (get filter-count property) u1) })
    )
    
    (var-set filter-nonce filter-id)
    (ok filter-id)
  )
)

(define-public (update-filter-status (filter-id uint) (new-status uint))
  (let
    (
      (filter (unwrap! (map-get? filters filter-id) err-filter-not-found))
      (property-id (get property-id filter))
      (manager (unwrap! (map-get? property-managers property-id) err-not-authorized))
    )
    (asserts! (or 
      (is-eq tx-sender manager)
      (default-to false (map-get? authorized-technicians tx-sender))
    ) err-not-authorized)
    
    (asserts! (<= new-status status-replaced) err-invalid-status)
    
    (ok (map-set filters filter-id
      (merge filter { status: new-status })
    ))
  )
)

(define-public (replace-filter (filter-id uint) (new-scheduled-replacement uint))
  (let
    (
      (filter (unwrap! (map-get? filters filter-id) err-filter-not-found))
      (property-id (get property-id filter))
    )
    (asserts! (default-to false (map-get? authorized-technicians tx-sender)) err-technician-not-authorized)
    (asserts! (> new-scheduled-replacement block-height) err-invalid-date)
    
    (ok (map-set filters filter-id
      (merge filter {
        last-replacement: block-height,
        scheduled-replacement: new-scheduled-replacement,
        status: status-active,
        efficiency-rating: u100
      })
    ))
  )
)

;; Service record functions
(define-public (log-service-record
    (filter-id uint)
    (work-performed (string-ascii 200))
    (air-quality-before uint)
    (air-quality-after uint)
    (system-efficiency uint))
  (let
    (
      (service-id (+ (var-get service-nonce) u1))
      (filter (unwrap! (map-get? filters filter-id) err-filter-not-found))
    )
    (asserts! (default-to false (map-get? authorized-technicians tx-sender)) err-technician-not-authorized)
    
    (map-set service-records service-id {
      filter-id: filter-id,
      technician: tx-sender,
      service-date: block-height,
      work-performed: work-performed,
      air-quality-before: air-quality-before,
      air-quality-after: air-quality-after,
      system-efficiency: system-efficiency
    })
    
    (var-set service-nonce service-id)
    (ok service-id)
  )
)

;; Air quality monitoring functions
(define-public (log-air-quality
    (property-id uint)
    (particulate-level uint)
    (air-flow-rate uint)
    (temperature uint)
    (humidity uint))
  (let
    (
      (log-id (+ (var-get air-quality-nonce) u1))
      (property (unwrap! (map-get? properties property-id) err-property-not-found))
      (manager (unwrap! (map-get? property-managers property-id) err-not-authorized))
    )
    (asserts! (or
      (is-eq tx-sender manager)
      (default-to false (map-get? authorized-technicians tx-sender))
    ) err-not-authorized)
    
    (map-set air-quality-logs log-id {
      property-id: property-id,
      measurement-date: block-height,
      particulate-level: particulate-level,
      air-flow-rate: air-flow-rate,
      temperature: temperature,
      humidity: humidity
    })
    
    (var-set air-quality-nonce log-id)
    (ok log-id)
  )
)

(define-public (update-filter-efficiency (filter-id uint) (efficiency uint))
  (let
    (
      (filter (unwrap! (map-get? filters filter-id) err-filter-not-found))
    )
    (asserts! (default-to false (map-get? authorized-technicians tx-sender)) err-technician-not-authorized)
    (asserts! (<= efficiency u100) err-invalid-status)
    
    (ok (map-set filters filter-id
      (merge filter { efficiency-rating: efficiency })
    ))
  )
)

;; read only functions
(define-read-only (get-property (property-id uint))
  (ok (map-get? properties property-id))
)

(define-read-only (get-filter (filter-id uint))
  (ok (map-get? filters filter-id))
)

(define-read-only (get-service-record (service-id uint))
  (ok (map-get? service-records service-id))
)

(define-read-only (get-air-quality-log (log-id uint))
  (ok (map-get? air-quality-logs log-id))
)

(define-read-only (is-technician-authorized (technician principal))
  (ok (default-to false (map-get? authorized-technicians technician)))
)

(define-read-only (get-property-manager (property-id uint))
  (ok (map-get? property-managers property-id))
)

(define-read-only (get-property-count)
  (ok (var-get property-nonce))
)

(define-read-only (get-filter-count)
  (ok (var-get filter-nonce))
)

(define-read-only (get-service-count)
  (ok (var-get service-nonce))
)

(define-read-only (get-air-quality-log-count)
  (ok (var-get air-quality-nonce))
)

(define-read-only (filter-needs-replacement (filter-id uint))
  (match (map-get? filters filter-id)
    filter (ok (>= block-height (get scheduled-replacement filter)))
    (ok false)
  )
)
