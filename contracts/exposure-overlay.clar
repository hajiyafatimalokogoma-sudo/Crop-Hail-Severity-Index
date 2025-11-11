;; title: exposure-overlay
;; version: 1.0.0
;; summary: Intersects hail swaths with insured field polygons
;; description: This contract manages spatial analysis between hail events and
;;              insured agricultural fields to calculate coverage impact

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-field-not-found (err u201))
(define-constant err-field-already-registered (err u202))
(define-constant err-unauthorized (err u203))
(define-constant err-invalid-coordinates (err u204))
(define-constant err-invalid-area (err u205))
(define-constant err-assessment-not-found (err u206))

;; Coordinate bounds (in millionths of degrees)
(define-constant min-latitude -90000000)
(define-constant max-latitude 90000000)
(define-constant min-longitude -180000000)
(define-constant max-longitude 180000000)

;; Coverage threshold percentages (multiplied by 100)
(define-constant min-coverage-threshold u0)
(define-constant max-coverage-threshold u10000) ;; 100.00%

;; data vars
(define-data-var field-counter uint u0)
(define-data-var assessment-counter uint u0)
(define-data-var system-active bool true)

;; data maps
;; Store insured field information
(define-map insured-fields
  { field-id: uint }
  {
    owner: principal,
    center-latitude: int,
    center-longitude: int,
    field-area: uint,
    crop-type: (string-ascii 32),
    policy-id: (string-ascii 64),
    registered-at: uint,
    active: bool
  }
)

;; Store field boundaries as polygon vertices
(define-map field-boundaries
  { field-id: uint }
  {
    vertices: (list 20 { lat: int, lon: int }),
    perimeter: uint
  }
)

;; Store field owner mappings
(define-map owner-fields
  { owner: principal }
  { field-ids: (list 100 uint) }
)

;; Store hail impact assessments
(define-map hail-assessments
  { assessment-id: uint }
  {
    field-id: uint,
    hail-event-id: uint,
    coverage-fraction: uint,
    intersection-area: uint,
    assessed-at: uint,
    assessor: principal
  }
)

;; Map field to its impact assessments
(define-map field-assessments
  { field-id: uint }
  { assessment-ids: (list 50 uint) }
)

;; Store impact severity levels
(define-map impact-severity
  { assessment-id: uint }
  {
    severity-level: (string-ascii 16),
    damage-estimate: uint,
    notes: (string-ascii 256)
  }
)

;; public functions

;; Register a new insured field
(define-public (register-field
  (center-lat int)
  (center-lon int)
  (field-area uint)
  (crop-type (string-ascii 32))
  (policy-id (string-ascii 64))
  (vertices (list 20 { lat: int, lon: int }))
)
  (let
    (
      (field-id (+ (var-get field-counter) u1))
      (perimeter (calculate-perimeter vertices))
    )
    ;; Validate coordinates
    (asserts! (is-valid-coordinate center-lat center-lon) err-invalid-coordinates)
    (asserts! (> field-area u0) err-invalid-area)
    (asserts! (var-get system-active) err-unauthorized)
    
    ;; Store field data
    (map-set insured-fields
      { field-id: field-id }
      {
        owner: tx-sender,
        center-latitude: center-lat,
        center-longitude: center-lon,
        field-area: field-area,
        crop-type: crop-type,
        policy-id: policy-id,
        registered-at: stacks-block-height,
        active: true
      }
    )
    
    ;; Store field boundaries
    (map-set field-boundaries
      { field-id: field-id }
      { vertices: vertices, perimeter: perimeter }
    )
    
    ;; Update owner mapping
    (update-owner-fields tx-sender field-id)
    
    ;; Increment counter
    (var-set field-counter field-id)
    
    (ok field-id)
  )
)

;; Deactivate a field
(define-public (deactivate-field (field-id uint))
  (let
    (
      (field (unwrap! (map-get? insured-fields { field-id: field-id }) err-field-not-found))
    )
    (asserts! (is-eq tx-sender (get owner field)) err-unauthorized)
    
    (ok (map-set insured-fields
      { field-id: field-id }
      (merge field { active: false })
    ))
  )
)

;; Submit a hail impact assessment
(define-public (submit-assessment
  (field-id uint)
  (hail-event-id uint)
  (coverage-fraction uint)
  (intersection-area uint)
)
  (let
    (
      (assessment-id (+ (var-get assessment-counter) u1))
      (field (unwrap! (map-get? insured-fields { field-id: field-id }) err-field-not-found))
    )
    ;; Validate field exists and is active
    (asserts! (get active field) err-unauthorized)
    ;; Validate coverage fraction
    (asserts! (<= coverage-fraction max-coverage-threshold) err-invalid-area)
    
    ;; Store assessment
    (map-set hail-assessments
      { assessment-id: assessment-id }
      {
        field-id: field-id,
        hail-event-id: hail-event-id,
        coverage-fraction: coverage-fraction,
        intersection-area: intersection-area,
        assessed-at: stacks-block-height,
        assessor: tx-sender
      }
    )
    
    ;; Update field assessments index
    (update-field-assessments field-id assessment-id)
    
    ;; Increment counter
    (var-set assessment-counter assessment-id)
    
    (ok assessment-id)
  )
)

;; Record impact severity details
(define-public (record-severity
  (assessment-id uint)
  (severity-level (string-ascii 16))
  (damage-estimate uint)
  (notes (string-ascii 256))
)
  (let
    (
      (assessment (unwrap! (map-get? hail-assessments { assessment-id: assessment-id }) err-assessment-not-found))
      (field (unwrap! (map-get? insured-fields { field-id: (get field-id assessment) }) err-field-not-found))
    )
    ;; Only field owner or assessor can record severity
    (asserts! (or (is-eq tx-sender (get owner field)) (is-eq tx-sender (get assessor assessment))) err-unauthorized)
    
    (ok (map-set impact-severity
      { assessment-id: assessment-id }
      {
        severity-level: severity-level,
        damage-estimate: damage-estimate,
        notes: notes
      }
    ))
  )
)

;; Update field boundaries
(define-public (update-boundaries (field-id uint) (new-vertices (list 20 { lat: int, lon: int })))
  (let
    (
      (field (unwrap! (map-get? insured-fields { field-id: field-id }) err-field-not-found))
      (perimeter (calculate-perimeter new-vertices))
    )
    (asserts! (is-eq tx-sender (get owner field)) err-unauthorized)
    
    (ok (map-set field-boundaries
      { field-id: field-id }
      { vertices: new-vertices, perimeter: perimeter }
    ))
  )
)

;; Toggle system active state
(define-public (set-system-status (active bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (var-set system-active active))
  )
)

;; read only functions

;; Get field details
(define-read-only (get-field (field-id uint))
  (map-get? insured-fields { field-id: field-id })
)

;; Get field boundaries
(define-read-only (get-field-boundaries (field-id uint))
  (map-get? field-boundaries { field-id: field-id })
)

;; Get fields owned by a principal
(define-read-only (get-owner-fields (owner principal))
  (map-get? owner-fields { owner: owner })
)

;; Get assessment details
(define-read-only (get-assessment (assessment-id uint))
  (map-get? hail-assessments { assessment-id: assessment-id })
)

;; Get assessments for a field
(define-read-only (get-field-assessments-list (field-id uint))
  (map-get? field-assessments { field-id: field-id })
)

;; Get severity details for an assessment
(define-read-only (get-severity-details (assessment-id uint))
  (map-get? impact-severity { assessment-id: assessment-id })
)

;; Get total field count
(define-read-only (get-field-count)
  (ok (var-get field-counter))
)

;; Get total assessment count
(define-read-only (get-assessment-count)
  (ok (var-get assessment-counter))
)

;; Get system status
(define-read-only (get-system-status)
  (ok {
    active: (var-get system-active),
    total-fields: (var-get field-counter),
    total-assessments: (var-get assessment-counter)
  })
)

;; Calculate coverage percentage
(define-read-only (calculate-coverage-percent (assessment-id uint))
  (match (map-get? hail-assessments { assessment-id: assessment-id })
    assessment (ok (get coverage-fraction assessment))
    err-assessment-not-found
  )
)

;; private functions

;; Validate coordinate ranges
(define-private (is-valid-coordinate (lat int) (lon int))
  (and
    (>= lat min-latitude)
    (<= lat max-latitude)
    (>= lon min-longitude)
    (<= lon max-longitude)
  )
)

;; Calculate perimeter (simplified estimation)
(define-private (calculate-perimeter (vertices (list 20 { lat: int, lon: int })))
  (* (len vertices) u1000) ;; Simplified calculation
)

;; Update owner fields mapping
(define-private (update-owner-fields (owner principal) (field-id uint))
  (match (map-get? owner-fields { owner: owner })
    existing-data
      (map-set owner-fields
        { owner: owner }
        { field-ids: (unwrap-panic (as-max-len? (append (get field-ids existing-data) field-id) u100)) }
      )
    (map-set owner-fields
      { owner: owner }
      { field-ids: (list field-id) }
    )
  )
)

;; Update field assessments index
(define-private (update-field-assessments (field-id uint) (assessment-id uint))
  (match (map-get? field-assessments { field-id: field-id })
    existing-data
      (map-set field-assessments
        { field-id: field-id }
        { assessment-ids: (unwrap-panic (as-max-len? (append (get assessment-ids existing-data) assessment-id) u50)) }
      )
    (map-set field-assessments
      { field-id: field-id }
      { assessment-ids: (list assessment-id) }
    )
  )
)

