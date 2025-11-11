;; title: hail-payouts
;; version: 1.0.0
;; summary: Tiered payouts by swath severity and field coverage fraction
;; description: This contract implements parametric payout logic for hail insurance
;;              claims based on severity levels and coverage fractions

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-policy-not-found (err u301))
(define-constant err-claim-not-found (err u302))
(define-constant err-insufficient-funds (err u303))
(define-constant err-claim-already-processed (err u304))
(define-constant err-unauthorized (err u305))
(define-constant err-invalid-amount (err u306))
(define-constant err-invalid-tier (err u307))
(define-constant err-policy-expired (err u308))
(define-constant err-policy-inactive (err u309))

;; Severity tier thresholds (coverage percentage * 100)
(define-constant tier-1-threshold u1000)  ;; 10.00%
(define-constant tier-2-threshold u2500)  ;; 25.00%
(define-constant tier-3-threshold u5000)  ;; 50.00%
(define-constant tier-4-threshold u7500)  ;; 75.00%

;; Payout multipliers (percentage of policy limit * 100)
(define-constant tier-1-multiplier u1000)  ;; 10.00%
(define-constant tier-2-multiplier u2500)  ;; 25.00%
(define-constant tier-3-multiplier u5000)  ;; 50.00%
(define-constant tier-4-multiplier u7500)  ;; 75.00%
(define-constant tier-5-multiplier u10000) ;; 100.00%

(define-constant percentage-divisor u10000)

;; data vars
(define-data-var policy-counter uint u0)
(define-data-var claim-counter uint u0)
(define-data-var total-payouts uint u0)
(define-data-var system-active bool true)
(define-data-var insurance-pool uint u0)

;; data maps
;; Store insurance policies
(define-map insurance-policies
  { policy-id: uint }
  {
    policyholder: principal,
    field-id: uint,
    policy-limit: uint,
    premium-paid: uint,
    start-block: uint,
    end-block: uint,
    active: bool,
    claims-count: uint
  }
)

;; Store payout claims
(define-map payout-claims
  { claim-id: uint }
  {
    policy-id: uint,
    assessment-id: uint,
    hail-event-id: uint,
    coverage-fraction: uint,
    severity-tier: uint,
    payout-amount: uint,
    claimed-at: uint,
    processed: bool,
    paid-at: uint,
    claimant: principal
  }
)

;; Map policies to claims
(define-map policy-claims
  { policy-id: uint }
  { claim-ids: (list 50 uint) }
)

;; Map policyholders to their policies
(define-map holder-policies
  { holder: principal }
  { policy-ids: (list 100 uint) }
)

;; Store payout tier statistics
(define-map tier-statistics
  { tier: uint }
  {
    claims-count: uint,
    total-paid: uint
  }
)

;; Store premium contributions
(define-map premium-ledger
  { policy-id: uint, contributor: principal }
  { amount: uint, contributed-at: uint }
)

;; public functions

;; Create a new insurance policy
(define-public (create-policy
  (field-id uint)
  (policy-limit uint)
  (premium-amount uint)
  (duration-blocks uint)
)
  (let
    (
      (policy-id (+ (var-get policy-counter) u1))
      (end-block (+ stacks-block-height duration-blocks))
    )
    ;; Validate inputs
    (asserts! (> policy-limit u0) err-invalid-amount)
    (asserts! (> premium-amount u0) err-invalid-amount)
    (asserts! (var-get system-active) err-unauthorized)
    
    ;; Create policy
    (map-set insurance-policies
      { policy-id: policy-id }
      {
        policyholder: tx-sender,
        field-id: field-id,
        policy-limit: policy-limit,
        premium-paid: premium-amount,
        start-block: stacks-block-height,
        end-block: end-block,
        active: true,
        claims-count: u0
      }
    )
    
    ;; Record premium payment
    (map-set premium-ledger
      { policy-id: policy-id, contributor: tx-sender }
      { amount: premium-amount, contributed-at: stacks-block-height }
    )
    
    ;; Update holder mapping
    (update-holder-policies tx-sender policy-id)
    
    ;; Add to insurance pool
    (var-set insurance-pool (+ (var-get insurance-pool) premium-amount))
    
    ;; Increment counter
    (var-set policy-counter policy-id)
    
    (ok policy-id)
  )
)

;; Submit a payout claim
(define-public (submit-claim
  (policy-id uint)
  (assessment-id uint)
  (hail-event-id uint)
  (coverage-fraction uint)
)
  (let
    (
      (claim-id (+ (var-get claim-counter) u1))
      (policy (unwrap! (map-get? insurance-policies { policy-id: policy-id }) err-policy-not-found))
      (severity-tier (calculate-severity-tier coverage-fraction))
      (payout-amount (calculate-payout (get policy-limit policy) coverage-fraction severity-tier))
    )
    ;; Validate policy
    (asserts! (is-eq tx-sender (get policyholder policy)) err-unauthorized)
    (asserts! (get active policy) err-policy-inactive)
    (asserts! (<= stacks-block-height (get end-block policy)) err-policy-expired)
    (asserts! (>= (var-get insurance-pool) payout-amount) err-insufficient-funds)
    
    ;; Create claim
    (map-set payout-claims
      { claim-id: claim-id }
      {
        policy-id: policy-id,
        assessment-id: assessment-id,
        hail-event-id: hail-event-id,
        coverage-fraction: coverage-fraction,
        severity-tier: severity-tier,
        payout-amount: payout-amount,
        claimed-at: stacks-block-height,
        processed: false,
        paid-at: u0,
        claimant: tx-sender
      }
    )
    
    ;; Update policy claims index
    (update-policy-claims policy-id claim-id)
    
    ;; Increment claim counter
    (var-set claim-counter claim-id)
    
    (ok claim-id)
  )
)

;; Process and pay a claim
(define-public (process-claim (claim-id uint))
  (let
    (
      (claim (unwrap! (map-get? payout-claims { claim-id: claim-id }) err-claim-not-found))
      (policy (unwrap! (map-get? insurance-policies { policy-id: (get policy-id claim) }) err-policy-not-found))
      (payout-amount (get payout-amount claim))
    )
    ;; Validate claim
    (asserts! (not (get processed claim)) err-claim-already-processed)
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get claimant claim))) err-unauthorized)
    (asserts! (>= (var-get insurance-pool) payout-amount) err-insufficient-funds)
    
    ;; Update claim status
    (map-set payout-claims
      { claim-id: claim-id }
      (merge claim { processed: true, paid-at: stacks-block-height })
    )
    
    ;; Update policy claims count
    (map-set insurance-policies
      { policy-id: (get policy-id claim) }
      (merge policy { claims-count: (+ (get claims-count policy) u1) })
    )
    
    ;; Update tier statistics
    (update-tier-stats (get severity-tier claim) payout-amount)
    
    ;; Update totals
    (var-set total-payouts (+ (var-get total-payouts) payout-amount))
    (var-set insurance-pool (- (var-get insurance-pool) payout-amount))
    
    (ok payout-amount)
  )
)

;; Deactivate a policy
(define-public (deactivate-policy (policy-id uint))
  (let
    (
      (policy (unwrap! (map-get? insurance-policies { policy-id: policy-id }) err-policy-not-found))
    )
    (asserts! (is-eq tx-sender (get policyholder policy)) err-unauthorized)
    
    (ok (map-set insurance-policies
      { policy-id: policy-id }
      (merge policy { active: false })
    ))
  )
)

;; Add funds to insurance pool
(define-public (fund-pool (amount uint))
  (begin
    (asserts! (> amount u0) err-invalid-amount)
    (var-set insurance-pool (+ (var-get insurance-pool) amount))
    (ok (var-get insurance-pool))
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

;; Get policy details
(define-read-only (get-policy (policy-id uint))
  (map-get? insurance-policies { policy-id: policy-id })
)

;; Get claim details
(define-read-only (get-claim (claim-id uint))
  (map-get? payout-claims { claim-id: claim-id })
)

;; Get policies for a holder
(define-read-only (get-holder-policies (holder principal))
  (map-get? holder-policies { holder: holder })
)

;; Get claims for a policy
(define-read-only (get-policy-claims-list (policy-id uint))
  (map-get? policy-claims { policy-id: policy-id })
)

;; Get tier statistics
(define-read-only (get-tier-stats (tier uint))
  (map-get? tier-statistics { tier: tier })
)

;; Get insurance pool balance
(define-read-only (get-pool-balance)
  (ok (var-get insurance-pool))
)

;; Get total payouts
(define-read-only (get-total-payouts)
  (ok (var-get total-payouts))
)

;; Get system status
(define-read-only (get-system-status)
  (ok {
    active: (var-get system-active),
    total-policies: (var-get policy-counter),
    total-claims: (var-get claim-counter),
    pool-balance: (var-get insurance-pool),
    total-paid: (var-get total-payouts)
  })
)

;; Calculate potential payout
(define-read-only (estimate-payout (policy-limit uint) (coverage-fraction uint))
  (let
    (
      (tier (calculate-severity-tier coverage-fraction))
    )
    (ok (calculate-payout policy-limit coverage-fraction tier))
  )
)

;; private functions

;; Calculate severity tier based on coverage fraction
(define-private (calculate-severity-tier (coverage-fraction uint))
  (if (>= coverage-fraction tier-4-threshold)
    u5
    (if (>= coverage-fraction tier-3-threshold)
      u4
      (if (>= coverage-fraction tier-2-threshold)
        u3
        (if (>= coverage-fraction tier-1-threshold)
          u2
          u1
        )
      )
    )
  )
)

;; Calculate payout amount
(define-private (calculate-payout (policy-limit uint) (coverage-fraction uint) (tier uint))
  (let
    (
      (multiplier (get-tier-multiplier tier))
    )
    (/ (* policy-limit multiplier) percentage-divisor)
  )
)

;; Get multiplier for severity tier
(define-private (get-tier-multiplier (tier uint))
  (if (is-eq tier u5)
    tier-5-multiplier
    (if (is-eq tier u4)
      tier-4-multiplier
      (if (is-eq tier u3)
        tier-3-multiplier
        (if (is-eq tier u2)
          tier-2-multiplier
          tier-1-multiplier
        )
      )
    )
  )
)

;; Update holder policies mapping
(define-private (update-holder-policies (holder principal) (policy-id uint))
  (match (map-get? holder-policies { holder: holder })
    existing-data
      (map-set holder-policies
        { holder: holder }
        { policy-ids: (unwrap-panic (as-max-len? (append (get policy-ids existing-data) policy-id) u100)) }
      )
    (map-set holder-policies
      { holder: holder }
      { policy-ids: (list policy-id) }
    )
  )
)

;; Update policy claims index
(define-private (update-policy-claims (policy-id uint) (claim-id uint))
  (match (map-get? policy-claims { policy-id: policy-id })
    existing-data
      (map-set policy-claims
        { policy-id: policy-id }
        { claim-ids: (unwrap-panic (as-max-len? (append (get claim-ids existing-data) claim-id) u50)) }
      )
    (map-set policy-claims
      { policy-id: policy-id }
      { claim-ids: (list claim-id) }
    )
  )
)

;; Update tier statistics
(define-private (update-tier-stats (tier uint) (amount uint))
  (match (map-get? tier-statistics { tier: tier })
    existing-stats
      (map-set tier-statistics
        { tier: tier }
        {
          claims-count: (+ (get claims-count existing-stats) u1),
          total-paid: (+ (get total-paid existing-stats) amount)
        }
      )
    (map-set tier-statistics
      { tier: tier }
      { claims-count: u1, total-paid: amount }
    )
  )
)

