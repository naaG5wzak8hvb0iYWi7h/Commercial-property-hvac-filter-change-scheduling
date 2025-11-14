;; Filter Change Scheduler Contract
;; Track filter installation dates, schedule replacements, coordinate service, monitor air quality, and optimize system efficiency

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-data (err u104))
(define-constant err-not-due (err u105))
(define-constant err-already-completed (err u106))

;; Data Variables
(define-data-var filter-nonce uint u0)
(define-data-var schedule-nonce uint u0)
(define-data-var service-nonce uint u0)
(define-data-var air-quality-nonce uint u0)
(define-data-var total-filters-registered uint u0)
(define-data-var total-replacements-completed uint u0)

;; Data Maps

;; Filter registry
(define-map filters
  { filter-id: uint }
  {
    location: (string-ascii 200),
    unit-identifier: (string-ascii 100),
    filter-type: (string-ascii 100),
    filter-size: (string-ascii 50),
    manufacturer: (string-ascii 100),
    installation-date: uint,
    expected-lifespan-days: uint,
    last-replacement-date: uint,
    status: (string-ascii 20),
    registered-by: principal,
    notes: (string-ascii 500)
  }
)

;; Replacement schedules
(define-map replacement-schedules
  { schedule-id: uint }
  {
    filter-id: uint,
    scheduled-date: uint,
    priority: (string-ascii 20),
    assigned-technician: (optional principal),
    status: (string-ascii 20),
    created-at: uint,
    completed-at: (optional uint),
    notes: (string-ascii 500)
  }
)

;; Service records
(define-map service-records
  { service-id: uint }
  {
    schedule-id: uint,
    filter-id: uint,
    service-date: uint,
    technician: principal,
    old-filter-condition: (string-ascii 100),
    new-filter-installed: bool,
    issues-found: (string-ascii 500),
    air-quality-before: uint,
    air-quality-after: uint,
    next-service-date: uint,
    service-cost: uint
  }
)

;; Air quality metrics
(define-map air-quality-readings
  { reading-id: uint }
  {
    filter-id: uint,
    location: (string-ascii 200),
    timestamp: uint,
    air-quality-index: uint,
    particulate-level: uint,
    system-efficiency: uint,
    recorded-by: principal
  }
)

;; Filter to schedule mapping
(define-map filter-active-schedule
  { filter-id: uint }
  { schedule-id: uint }
)

;; Technician authorization
(define-map authorized-technicians
  { technician-address: principal }
  {
    is-authorized: bool,
    name: (string-ascii 100),
    specialization: (string-ascii 100),
    added-at: uint
  }
)

;; Property manager authorization
(define-map authorized-managers
  { manager-address: principal }
  {
    is-authorized: bool,
    properties: (string-ascii 500),
    added-at: uint
  }
)

;; Filter statistics
(define-map filter-statistics
  { filter-id: uint }
  {
    total-replacements: uint,
    total-service-cost: uint,
    average-lifespan: uint,
    last-service-date: uint
  }
)

;; Read-only functions

(define-read-only (get-filter (filter-id uint))
  (map-get? filters { filter-id: filter-id })
)

(define-read-only (get-schedule (schedule-id uint))
  (map-get? replacement-schedules { schedule-id: schedule-id })
)

(define-read-only (get-service-record (service-id uint))
  (map-get? service-records { service-id: service-id })
)

(define-read-only (get-air-quality-reading (reading-id uint))
  (map-get? air-quality-readings { reading-id: reading-id })
)

(define-read-only (get-filter-active-schedule (filter-id uint))
  (map-get? filter-active-schedule { filter-id: filter-id })
)

(define-read-only (is-technician-authorized (technician principal))
  (default-to false
    (get is-authorized (map-get? authorized-technicians { technician-address: technician }))
  )
)

(define-read-only (is-manager-authorized (manager principal))
  (default-to false
    (get is-authorized (map-get? authorized-managers { manager-address: manager }))
  )
)

(define-read-only (get-filter-stats (filter-id uint))
  (map-get? filter-statistics { filter-id: filter-id })
)

(define-read-only (get-total-filters)
  (ok (var-get total-filters-registered))
)

(define-read-only (get-total-replacements)
  (ok (var-get total-replacements-completed))
)

(define-read-only (check-filter-due-for-replacement (filter-id uint))
  (match (get-filter filter-id)
    filter-data
      (let
        (
          (last-replacement (get last-replacement-date filter-data))
          (lifespan (get expected-lifespan-days filter-data))
          (due-date (+ last-replacement lifespan))
        )
        (ok (>= block-height due-date))
      )
    (err err-not-found)
  )
)

;; Public functions

;; Authorization management
(define-public (add-authorized-technician (technician principal) (name (string-ascii 100)) (specialization (string-ascii 100)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-technicians
      { technician-address: technician }
      {
        is-authorized: true,
        name: name,
        specialization: specialization,
        added-at: block-height
      }
    ))
  )
)

(define-public (add-authorized-manager (manager principal) (properties (string-ascii 500)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-managers
      { manager-address: manager }
      {
        is-authorized: true,
        properties: properties,
        added-at: block-height
      }
    ))
  )
)

(define-public (remove-authorized-technician (technician principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-delete authorized-technicians { technician-address: technician }))
  )
)

;; Register new filter
(define-public (register-filter
  (location (string-ascii 200))
  (unit-identifier (string-ascii 100))
  (filter-type (string-ascii 100))
  (filter-size (string-ascii 50))
  (manufacturer (string-ascii 100))
  (expected-lifespan-days uint)
  (notes (string-ascii 500))
)
  (let
    (
      (new-filter-id (+ (var-get filter-nonce) u1))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-manager-authorized tx-sender)) err-unauthorized)
    (asserts! (> expected-lifespan-days u0) err-invalid-data)
    
    (map-set filters
      { filter-id: new-filter-id }
      {
        location: location,
        unit-identifier: unit-identifier,
        filter-type: filter-type,
        filter-size: filter-size,
        manufacturer: manufacturer,
        installation-date: block-height,
        expected-lifespan-days: expected-lifespan-days,
        last-replacement-date: block-height,
        status: "active",
        registered-by: tx-sender,
        notes: notes
      }
    )
    
    (map-set filter-statistics
      { filter-id: new-filter-id }
      {
        total-replacements: u0,
        total-service-cost: u0,
        average-lifespan: expected-lifespan-days,
        last-service-date: block-height
      }
    )
    
    (var-set filter-nonce new-filter-id)
    (var-set total-filters-registered (+ (var-get total-filters-registered) u1))
    (ok new-filter-id)
  )
)

;; Create replacement schedule
(define-public (create-replacement-schedule
  (filter-id uint)
  (scheduled-date uint)
  (priority (string-ascii 20))
  (notes (string-ascii 500))
)
  (let
    (
      (new-schedule-id (+ (var-get schedule-nonce) u1))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-manager-authorized tx-sender)) err-unauthorized)
    (asserts! (is-some (get-filter filter-id)) err-not-found)
    (asserts! (>= scheduled-date block-height) err-invalid-data)
    
    (map-set replacement-schedules
      { schedule-id: new-schedule-id }
      {
        filter-id: filter-id,
        scheduled-date: scheduled-date,
        priority: priority,
        assigned-technician: none,
        status: "scheduled",
        created-at: block-height,
        completed-at: none,
        notes: notes
      }
    )
    
    (map-set filter-active-schedule
      { filter-id: filter-id }
      { schedule-id: new-schedule-id }
    )
    
    (var-set schedule-nonce new-schedule-id)
    (ok new-schedule-id)
  )
)

;; Assign technician to schedule
(define-public (assign-technician (schedule-id uint) (technician principal))
  (let
    (
      (schedule (unwrap! (get-schedule schedule-id) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-manager-authorized tx-sender)) err-unauthorized)
    (asserts! (is-technician-authorized technician) err-unauthorized)
    (asserts! (is-eq (get status schedule) "scheduled") err-invalid-data)
    
    (ok (map-set replacement-schedules
      { schedule-id: schedule-id }
      (merge schedule { assigned-technician: (some technician) })
    ))
  )
)

;; Record service completion
(define-public (record-service
  (schedule-id uint)
  (old-filter-condition (string-ascii 100))
  (new-filter-installed bool)
  (issues-found (string-ascii 500))
  (air-quality-before uint)
  (air-quality-after uint)
  (next-service-date uint)
  (service-cost uint)
)
  (let
    (
      (new-service-id (+ (var-get service-nonce) u1))
      (schedule (unwrap! (get-schedule schedule-id) err-not-found))
      (filter-id (get filter-id schedule))
      (filter-data (unwrap! (get-filter filter-id) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-technician-authorized tx-sender)) err-unauthorized)
    (asserts! (is-eq (get status schedule) "scheduled") err-already-completed)
    
    ;; Create service record
    (map-set service-records
      { service-id: new-service-id }
      {
        schedule-id: schedule-id,
        filter-id: filter-id,
        service-date: block-height,
        technician: tx-sender,
        old-filter-condition: old-filter-condition,
        new-filter-installed: new-filter-installed,
        issues-found: issues-found,
        air-quality-before: air-quality-before,
        air-quality-after: air-quality-after,
        next-service-date: next-service-date,
        service-cost: service-cost
      }
    )
    
    ;; Update schedule status
    (map-set replacement-schedules
      { schedule-id: schedule-id }
      (merge schedule {
        status: "completed",
        completed-at: (some block-height)
      })
    )
    
    ;; Update filter if new one installed
    (if new-filter-installed
      (map-set filters
        { filter-id: filter-id }
        (merge filter-data { last-replacement-date: block-height })
      )
      true
    )
    
    ;; Update filter statistics
    (match (get-filter-stats filter-id)
      stats
        (map-set filter-statistics
          { filter-id: filter-id }
          {
            total-replacements: (if new-filter-installed (+ (get total-replacements stats) u1) (get total-replacements stats)),
            total-service-cost: (+ (get total-service-cost stats) service-cost),
            average-lifespan: (get average-lifespan stats),
            last-service-date: block-height
          }
        )
      true
    )
    
    (var-set service-nonce new-service-id)
    (if new-filter-installed
      (var-set total-replacements-completed (+ (var-get total-replacements-completed) u1))
      true
    )
    (ok new-service-id)
  )
)

;; Record air quality reading
(define-public (record-air-quality
  (filter-id uint)
  (air-quality-index uint)
  (particulate-level uint)
  (system-efficiency uint)
)
  (let
    (
      (new-reading-id (+ (var-get air-quality-nonce) u1))
      (filter-data (unwrap! (get-filter filter-id) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-technician-authorized tx-sender) (is-manager-authorized tx-sender)) err-unauthorized)
    (asserts! (<= air-quality-index u500) err-invalid-data)
    (asserts! (<= system-efficiency u100) err-invalid-data)
    
    (map-set air-quality-readings
      { reading-id: new-reading-id }
      {
        filter-id: filter-id,
        location: (get location filter-data),
        timestamp: block-height,
        air-quality-index: air-quality-index,
        particulate-level: particulate-level,
        system-efficiency: system-efficiency,
        recorded-by: tx-sender
      }
    )
    
    (var-set air-quality-nonce new-reading-id)
    (ok new-reading-id)
  )
)

;; Update filter status
(define-public (update-filter-status (filter-id uint) (new-status (string-ascii 20)))
  (let
    (
      (filter-data (unwrap! (get-filter filter-id) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-manager-authorized tx-sender)) err-unauthorized)
    
    (ok (map-set filters
      { filter-id: filter-id }
      (merge filter-data { status: new-status })
    ))
  )
)

;; Cancel schedule
(define-public (cancel-schedule (schedule-id uint))
  (let
    (
      (schedule (unwrap! (get-schedule schedule-id) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-manager-authorized tx-sender)) err-unauthorized)
    (asserts! (is-eq (get status schedule) "scheduled") err-already-completed)
    
    (ok (map-set replacement-schedules
      { schedule-id: schedule-id }
      (merge schedule { status: "cancelled" })
    ))
  )
)

;; Reschedule replacement
(define-public (reschedule-replacement (schedule-id uint) (new-date uint))
  (let
    (
      (schedule (unwrap! (get-schedule schedule-id) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-manager-authorized tx-sender)) err-unauthorized)
    (asserts! (is-eq (get status schedule) "scheduled") err-already-completed)
    (asserts! (>= new-date block-height) err-invalid-data)
    
    (ok (map-set replacement-schedules
      { schedule-id: schedule-id }
      (merge schedule { scheduled-date: new-date })
    ))
  )
)


;; title: filter-change-scheduler
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

