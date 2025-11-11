;; title: hail-oracle
;; version: 1.0.0
;; summary: MRMS/MESH hail size swath inference with bias correction
;; description: This contract serves as the data oracle for hail events,
;;              ingesting radar-derived measurements and applying bias correction

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-invalid-hail-size (err u101))
(define-constant err-invalid-timestamp (err u102))
(define-constant err-event-not-found (err u103))
(define-constant err-event-already-exists (err u104))
(define-constant err-unauthorized (err u105))

;; Hail size thresholds in millimeters
(define-constant min-hail-size u5)
(define-constant max-hail-size u200)

;; Bias correction constants (multiplied by 100 for precision)
(define-constant bias-correction-factor u95) ;; 0.95
(define-constant correction-divisor u100)

;; data vars
(define-data-var event-counter uint u0)
(define-data-var oracle-active bool true)
(define-data-var last-update-height uint u0)

;; data maps
;; Store hail events with event-id as key
(define-map hail-events
  { event-id: uint }
  {
    timestamp: uint,
    latitude: int,
    longitude: int,
    raw-hail-size: uint,
    corrected-hail-size: uint,
    swath-radius: uint,
    confidence-level: uint,
    reporter: principal,
    verified: bool
  }
)

;; Map location coordinates to event IDs for spatial queries
(define-map location-events
  { lat-zone: int, lon-zone: int }
  { event-ids: (list 50 uint) }
)

;; Authorized data providers
(define-map authorized-oracles
  { oracle: principal }
  { active: bool, reports-count: uint }
)

;; Event verification records
(define-map event-verifications
  { event-id: uint, verifier: principal }
  { verified-at: uint, verification-data: (string-ascii 256) }
)

;; public functions

;; Initialize or update authorized oracle
(define-public (authorize-oracle (oracle principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-oracles
      { oracle: oracle }
      { active: true, reports-count: u0 }
    ))
  )
)

;; Deauthorize an oracle
(define-public (deauthorize-oracle (oracle principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-oracles
      { oracle: oracle }
      { active: false, reports-count: u0 }
    ))
  )
)

;; Submit a hail event report
(define-public (submit-hail-event
  (timestamp uint)
  (latitude int)
  (longitude int)
  (raw-hail-size uint)
  (swath-radius uint)
  (confidence-level uint)
)
  (let
    (
      (event-id (+ (var-get event-counter) u1))
      (corrected-size (apply-bias-correction raw-hail-size))
      (lat-zone (/ latitude 1000))
      (lon-zone (/ longitude 1000))
    )
    ;; Validate oracle authorization
    (asserts! (is-authorized-oracle tx-sender) err-unauthorized)
    ;; Validate hail size
    (asserts! (and (>= raw-hail-size min-hail-size) (<= raw-hail-size max-hail-size)) err-invalid-hail-size)
    ;; Validate timestamp
    (asserts! (> timestamp u0) err-invalid-timestamp)
    
    ;; Store the hail event
    (map-set hail-events
      { event-id: event-id }
      {
        timestamp: timestamp,
        latitude: latitude,
        longitude: longitude,
        raw-hail-size: raw-hail-size,
        corrected-hail-size: corrected-size,
        swath-radius: swath-radius,
        confidence-level: confidence-level,
        reporter: tx-sender,
        verified: false
      }
    )
    
    ;; Update location index
    (update-location-index lat-zone lon-zone event-id)
    
    ;; Update counter
    (var-set event-counter event-id)
    (var-set last-update-height stacks-block-height)
    
    ;; Increment oracle report count
    (increment-oracle-reports tx-sender)
    
    (ok event-id)
  )
)

;; Verify a hail event
(define-public (verify-event (event-id uint) (verification-note (string-ascii 256)))
  (let
    (
      (event (unwrap! (map-get? hail-events { event-id: event-id }) err-event-not-found))
    )
    (asserts! (is-authorized-oracle tx-sender) err-unauthorized)
    
    ;; Update event verification status
    (map-set hail-events
      { event-id: event-id }
      (merge event { verified: true })
    )
    
    ;; Record verification
    (map-set event-verifications
      { event-id: event-id, verifier: tx-sender }
      { verified-at: stacks-block-height, verification-data: verification-note }
    )
    
    (ok true)
  )
)

;; Toggle oracle system active state
(define-public (set-oracle-status (active bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (var-set oracle-active active))
  )
)

;; read only functions

;; Get hail event details by ID
(define-read-only (get-hail-event (event-id uint))
  (map-get? hail-events { event-id: event-id })
)

;; Get events in a location zone
(define-read-only (get-events-by-location (lat-zone int) (lon-zone int))
  (map-get? location-events { lat-zone: lat-zone, lon-zone: lon-zone })
)

;; Check if an oracle is authorized
(define-read-only (is-oracle-authorized (oracle principal))
  (match (map-get? authorized-oracles { oracle: oracle })
    oracle-data (get active oracle-data)
    false
  )
)

;; Get oracle statistics
(define-read-only (get-oracle-stats (oracle principal))
  (map-get? authorized-oracles { oracle: oracle })
)

;; Get total events count
(define-read-only (get-event-count)
  (ok (var-get event-counter))
)

;; Get oracle system status
(define-read-only (get-oracle-status)
  (ok {
    active: (var-get oracle-active),
    last-update: (var-get last-update-height),
    total-events: (var-get event-counter)
  })
)

;; Get corrected hail size for an event
(define-read-only (get-corrected-hail-size (event-id uint))
  (match (map-get? hail-events { event-id: event-id })
    event (ok (get corrected-hail-size event))
    err-event-not-found
  )
)

;; private functions

;; Apply bias correction to raw hail size
(define-private (apply-bias-correction (raw-size uint))
  (/ (* raw-size bias-correction-factor) correction-divisor)
)

;; Check if caller is authorized oracle
(define-private (is-authorized-oracle (oracle principal))
  (match (map-get? authorized-oracles { oracle: oracle })
    oracle-data (get active oracle-data)
    false
  )
)

;; Update location index with new event
(define-private (update-location-index (lat-zone int) (lon-zone int) (event-id uint))
  (match (map-get? location-events { lat-zone: lat-zone, lon-zone: lon-zone })
    existing-data
      (map-set location-events
        { lat-zone: lat-zone, lon-zone: lon-zone }
        { event-ids: (unwrap-panic (as-max-len? (append (get event-ids existing-data) event-id) u50)) }
      )
    (map-set location-events
      { lat-zone: lat-zone, lon-zone: lon-zone }
      { event-ids: (list event-id) }
    )
  )
)

;; Increment oracle report count
(define-private (increment-oracle-reports (oracle principal))
  (match (map-get? authorized-oracles { oracle: oracle })
    oracle-data
      (map-set authorized-oracles
        { oracle: oracle }
        (merge oracle-data { reports-count: (+ (get reports-count oracle-data) u1) })
      )
    false
  )
)

