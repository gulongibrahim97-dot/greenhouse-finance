;; Greenhouse Finance Platform - Crypto-Backed Greenhouse Leasing System
;; This contract manages greenhouse financing, farmer verification, lease agreements,
;; and collateralized payment systems for agricultural infrastructure

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_GREENHOUSE_NOT_FOUND (err u101))
(define-constant ERR_FARMER_NOT_FOUND (err u102))
(define-constant ERR_FARMER_NOT_VERIFIED (err u103))
(define-constant ERR_GREENHOUSE_NOT_AVAILABLE (err u104))
(define-constant ERR_INSUFFICIENT_COLLATERAL (err u105))
(define-constant ERR_LEASE_NOT_FOUND (err u106))
(define-constant ERR_LEASE_ALREADY_ACTIVE (err u107))
(define-constant ERR_PAYMENT_FAILED (err u108))
(define-constant ERR_ALREADY_REGISTERED (err u109))
(define-constant ERR_INVALID_PARAMETERS (err u110))
(define-constant ERR_LEASE_NOT_ACTIVE (err u111))
(define-constant ERR_PAYMENT_NOT_DUE (err u112))
(define-constant ERR_ALREADY_DEFAULTED (err u113))
(define-constant ERR_INSUFFICIENT_BALANCE (err u114))
(define-constant ERR_CONTRACT_PAUSED (err u115))

(define-constant MINIMUM_COLLATERAL_RATIO u150)
(define-constant PLATFORM_FEE_PERCENT u5)
(define-constant PAYMENT_GRACE_PERIOD_BLOCKS u4320)
(define-constant MIN_LEASE_DURATION_MONTHS u6)
(define-constant MAX_LEASE_DURATION_MONTHS u60)

;; Data Variables
(define-data-var greenhouse-id-nonce uint u0)
(define-data-var lease-id-nonce uint u0)
(define-data-var contract-paused bool false)
(define-data-var platform-admin principal CONTRACT_OWNER)
(define-data-var total-greenhouses-registered uint u0)
(define-data-var total-leases-created uint u0)
(define-data-var total-platform-fees-collected uint u0)

;; Data Maps
(define-map greenhouses
  { greenhouse-id: uint }
  {
    owner: principal,
    location-hash: (string-ascii 64),
    size-sqm: uint,
    monthly-lease-cost: uint,
    collateral-required: uint,
    lease-duration-months: uint,
    is-available: bool,
    total-leases-completed: uint,
    created-at-block: uint,
    equipment-value: uint,
    climate-control: bool
  }
)

(define-map farmers
  { farmer-address: principal }
  {
    is-verified: bool,
    reputation-score: uint,
    total-leases: uint,
    successful-payments: uint,
    missed-payments: uint,
    total-collateral-locked: uint,
    registration-block: uint,
    verification-date: uint
  }
)

(define-map lease-agreements
  { lease-id: uint }
  {
    greenhouse-id: uint,
    farmer: principal,
    owner: principal,
    monthly-payment: uint,
    collateral-amount: uint,
    start-block: uint,
    end-block: uint,
    lease-duration-months: uint,
    payments-made: uint,
    total-payments-due: uint,
    last-payment-block: uint,
    is-active: bool,
    is-defaulted: bool,
    next-payment-due-block: uint
  }
)

(define-map collateral-deposits
  { lease-id: uint }
  {
    amount: uint,
    locked-block: uint,
    is-locked: bool,
    liquidation-amount: uint
  }
)

(define-map owner-earnings
  { owner: principal, greenhouse-id: uint }
  { total-earned: uint, withdrawn: uint, pending: uint }
)

(define-map farmer-lease-history
  { farmer: principal, lease-id: uint }
  { completed: bool, on-time-payments: uint, late-payments: uint }
)

;; Read-only functions
(define-read-only (get-greenhouse-details (greenhouse-id uint))
  (map-get? greenhouses { greenhouse-id: greenhouse-id })
)

(define-read-only (get-farmer-profile (farmer-address principal))
  (map-get? farmers { farmer-address: farmer-address })
)

(define-read-only (get-lease-agreement (lease-id uint))
  (map-get? lease-agreements { lease-id: lease-id })
)

(define-read-only (get-collateral-info (lease-id uint))
  (map-get? collateral-deposits { lease-id: lease-id })
)

(define-read-only (get-owner-earnings-info (owner principal) (greenhouse-id uint))
  (map-get? owner-earnings { owner: owner, greenhouse-id: greenhouse-id })
)

(define-read-only (get-platform-stats)
  (ok {
    total-greenhouses: (var-get total-greenhouses-registered),
    total-leases: (var-get total-leases-created),
    platform-fees: (var-get total-platform-fees-collected),
    is-paused: (var-get contract-paused)
  })
)

(define-read-only (calculate-collateral-health (lease-id uint))
  (match (map-get? lease-agreements { lease-id: lease-id })
    lease-data
      (match (map-get? collateral-deposits { lease-id: lease-id })
        collateral-data
          (let
            (
              (remaining-payments (- (get total-payments-due lease-data) (get payments-made lease-data)))
              (remaining-obligation (* remaining-payments (get monthly-payment lease-data)))
              (collateral-ratio (if (> remaining-obligation u0)
                (/ (* (get amount collateral-data) u100) remaining-obligation)
                u0
              ))
            )
            (ok collateral-ratio)
          )
        ERR_LEASE_NOT_FOUND
      )
    ERR_LEASE_NOT_FOUND
  )
)


;; Public functions - Greenhouse Management
(define-public (register-greenhouse
    (location-hash (string-ascii 64))
    (size-sqm uint)
    (monthly-lease-cost uint)
    (collateral-required uint)
    (lease-duration-months uint)
    (equipment-value uint)
    (climate-control bool)
  )
  (let
    (
      (new-id (+ (var-get greenhouse-id-nonce) u1))
    )
    (asserts! (not (var-get contract-paused)) ERR_CONTRACT_PAUSED)
    (asserts! (and (> size-sqm u0) (> monthly-lease-cost u0)) ERR_INVALID_PARAMETERS)
    (asserts! (and
      (>= lease-duration-months MIN_LEASE_DURATION_MONTHS)
      (<= lease-duration-months MAX_LEASE_DURATION_MONTHS)
    ) ERR_INVALID_PARAMETERS)
    (asserts! (>= collateral-required (* monthly-lease-cost u2)) ERR_INVALID_PARAMETERS)
    
    (map-set greenhouses
      { greenhouse-id: new-id }
      {
        owner: tx-sender,
        location-hash: location-hash,
        size-sqm: size-sqm,
        monthly-lease-cost: monthly-lease-cost,
        collateral-required: collateral-required,
        lease-duration-months: lease-duration-months,
        is-available: true,
        total-leases-completed: u0,
        created-at-block: block-height,
        equipment-value: equipment-value,
        climate-control: climate-control
      }
    )
    
    (map-set owner-earnings
      { owner: tx-sender, greenhouse-id: new-id }
      { total-earned: u0, withdrawn: u0, pending: u0 }
    )
    
    (var-set greenhouse-id-nonce new-id)
    (var-set total-greenhouses-registered (+ (var-get total-greenhouses-registered) u1))
    (ok new-id)
  )
)

(define-public (update-greenhouse-availability (greenhouse-id uint) (available bool))
  (let
    (
      (greenhouse-data (unwrap! (map-get? greenhouses { greenhouse-id: greenhouse-id }) ERR_GREENHOUSE_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get owner greenhouse-data)) ERR_NOT_AUTHORIZED)
    (map-set greenhouses
      { greenhouse-id: greenhouse-id }
      (merge greenhouse-data { is-available: available })
    )
    (ok true)
  )
)

;; Public functions - Farmer Management
(define-public (register-farmer)
  (begin
    (asserts! (not (var-get contract-paused)) ERR_CONTRACT_PAUSED)
    (asserts! (is-none (map-get? farmers { farmer-address: tx-sender })) ERR_ALREADY_REGISTERED)
    
    (map-set farmers
      { farmer-address: tx-sender }
      {
        is-verified: false,
        reputation-score: u50,
        total-leases: u0,
        successful-payments: u0,
        missed-payments: u0,
        total-collateral-locked: u0,
        registration-block: block-height,
        verification-date: u0
      }
    )
    (ok true)
  )
)

(define-public (verify-farmer (farmer-address principal))
  (let
    (
      (farmer-data (unwrap! (map-get? farmers { farmer-address: farmer-address }) ERR_FARMER_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (var-get platform-admin)) ERR_NOT_AUTHORIZED)
    (map-set farmers
      { farmer-address: farmer-address }
      (merge farmer-data {
        is-verified: true,
        verification-date: block-height
      })
    )
    (ok true)
  )
)

;; Public functions - Lease Operations
(define-public (create-lease-application (greenhouse-id uint))
  (let
    (
      (greenhouse-data (unwrap! (map-get? greenhouses { greenhouse-id: greenhouse-id }) ERR_GREENHOUSE_NOT_FOUND))
      (farmer-data (unwrap! (map-get? farmers { farmer-address: tx-sender }) ERR_FARMER_NOT_FOUND))
      (new-lease-id (+ (var-get lease-id-nonce) u1))
      (total-payments (get lease-duration-months greenhouse-data))
      (blocks-per-month u4320)
    )
    (asserts! (not (var-get contract-paused)) ERR_CONTRACT_PAUSED)
    (asserts! (get is-verified farmer-data) ERR_FARMER_NOT_VERIFIED)
    (asserts! (get is-available greenhouse-data) ERR_GREENHOUSE_NOT_AVAILABLE)
    
    (map-set lease-agreements
      { lease-id: new-lease-id }
      {
        greenhouse-id: greenhouse-id,
        farmer: tx-sender,
        owner: (get owner greenhouse-data),
        monthly-payment: (get monthly-lease-cost greenhouse-data),
        collateral-amount: (get collateral-required greenhouse-data),
        start-block: block-height,
        end-block: (+ block-height (* blocks-per-month total-payments)),
        lease-duration-months: (get lease-duration-months greenhouse-data),
        payments-made: u0,
        total-payments-due: total-payments,
        last-payment-block: u0,
        is-active: false,
        is-defaulted: false,
        next-payment-due-block: (+ block-height blocks-per-month)
      }
    )
    
    (var-set lease-id-nonce new-lease-id)
    (var-set total-leases-created (+ (var-get total-leases-created) u1))
    (ok new-lease-id)
  )
)

(define-public (deposit-collateral-and-activate-lease (lease-id uint))
  (let
    (
      (lease-data (unwrap! (map-get? lease-agreements { lease-id: lease-id }) ERR_LEASE_NOT_FOUND))
      (farmer-data (unwrap! (map-get? farmers { farmer-address: tx-sender }) ERR_FARMER_NOT_FOUND))
      (collateral-amount (get collateral-amount lease-data))
    )
    (asserts! (not (var-get contract-paused)) ERR_CONTRACT_PAUSED)
    (asserts! (is-eq tx-sender (get farmer lease-data)) ERR_NOT_AUTHORIZED)
    (asserts! (not (get is-active lease-data)) ERR_LEASE_ALREADY_ACTIVE)
    
    (try! (stx-transfer? collateral-amount tx-sender (as-contract tx-sender)))
    
    (map-set collateral-deposits
      { lease-id: lease-id }
      {
        amount: collateral-amount,
        locked-block: block-height,
        is-locked: true,
        liquidation-amount: u0
      }
    )
    
    (map-set lease-agreements
      { lease-id: lease-id }
      (merge lease-data { is-active: true })
    )
    
    (map-set farmers
      { farmer-address: tx-sender }
      (merge farmer-data {
        total-leases: (+ (get total-leases farmer-data) u1),
        total-collateral-locked: (+ (get total-collateral-locked farmer-data) collateral-amount)
      })
    )
    
    (let
      (
        (greenhouse-data (unwrap! (map-get? greenhouses { greenhouse-id: (get greenhouse-id lease-data) }) ERR_GREENHOUSE_NOT_FOUND))
      )
      (map-set greenhouses
        { greenhouse-id: (get greenhouse-id lease-data) }
        (merge greenhouse-data { is-available: false })
      )
    )
    
    (ok true)
  )
)

(define-public (make-lease-payment (lease-id uint))
  (let
    (
      (lease-data (unwrap! (map-get? lease-agreements { lease-id: lease-id }) ERR_LEASE_NOT_FOUND))
      (farmer-data (unwrap! (map-get? farmers { farmer-address: tx-sender }) ERR_FARMER_NOT_FOUND))
      (payment-amount (get monthly-payment lease-data))
      (platform-fee (/ (* payment-amount PLATFORM_FEE_PERCENT) u100))
      (owner-payment (- payment-amount platform-fee))
      (greenhouse-id (get greenhouse-id lease-data))
      (owner (get owner lease-data))
    )
    (asserts! (not (var-get contract-paused)) ERR_CONTRACT_PAUSED)
    (asserts! (is-eq tx-sender (get farmer lease-data)) ERR_NOT_AUTHORIZED)
    (asserts! (get is-active lease-data) ERR_LEASE_NOT_ACTIVE)
    (asserts! (not (get is-defaulted lease-data)) ERR_ALREADY_DEFAULTED)
    (asserts! (< (get payments-made lease-data) (get total-payments-due lease-data)) ERR_INVALID_PARAMETERS)
    
    (try! (stx-transfer? payment-amount tx-sender (as-contract tx-sender)))
    
    (let
      (
        (earnings-data (default-to
          { total-earned: u0, withdrawn: u0, pending: u0 }
          (map-get? owner-earnings { owner: owner, greenhouse-id: greenhouse-id })
        ))
        (new-payments-made (+ (get payments-made lease-data) u1))
        (is-on-time (<= block-height (+ (get next-payment-due-block lease-data) PAYMENT_GRACE_PERIOD_BLOCKS)))
      )
      (map-set owner-earnings
        { owner: owner, greenhouse-id: greenhouse-id }
        {
          total-earned: (+ (get total-earned earnings-data) owner-payment),
          withdrawn: (get withdrawn earnings-data),
          pending: (+ (get pending earnings-data) owner-payment)
        }
      )
      
      (map-set lease-agreements
        { lease-id: lease-id }
        (merge lease-data {
          payments-made: new-payments-made,
          last-payment-block: block-height,
          next-payment-due-block: (+ (get next-payment-due-block lease-data) u4320)
        })
      )
      
      (map-set farmers
        { farmer-address: tx-sender }
        (merge farmer-data {
          successful-payments: (+ (get successful-payments farmer-data) u1),
          reputation-score: (if is-on-time
            (+ (get reputation-score farmer-data) u1)
            (get reputation-score farmer-data)
          ),
          missed-payments: (if is-on-time
            (get missed-payments farmer-data)
            (+ (get missed-payments farmer-data) u1)
          )
        })
      )
      
      (var-set total-platform-fees-collected (+ (var-get total-platform-fees-collected) platform-fee))
      
      (if (is-eq new-payments-made (get total-payments-due lease-data))
        (try! (complete-lease lease-id))
        true
      )
      
      (ok true)
    )
  )
)

(define-public (withdraw-owner-earnings (greenhouse-id uint))
  (let
    (
      (earnings-data (unwrap! (map-get? owner-earnings { owner: tx-sender, greenhouse-id: greenhouse-id }) ERR_NOT_AUTHORIZED))
      (pending-amount (get pending earnings-data))
    )
    (asserts! (> pending-amount u0) ERR_INSUFFICIENT_BALANCE)
    
    (try! (as-contract (stx-transfer? pending-amount tx-sender tx-sender)))
    
    (map-set owner-earnings
      { owner: tx-sender, greenhouse-id: greenhouse-id }
      {
        total-earned: (get total-earned earnings-data),
        withdrawn: (+ (get withdrawn earnings-data) pending-amount),
        pending: u0
      }
    )
    
    (ok pending-amount)
  )
)

(define-private (complete-lease (lease-id uint))
  (let
    (
      (lease-data (unwrap! (map-get? lease-agreements { lease-id: lease-id }) ERR_LEASE_NOT_FOUND))
      (collateral-data (unwrap! (map-get? collateral-deposits { lease-id: lease-id }) ERR_LEASE_NOT_FOUND))
      (farmer-data (unwrap! (map-get? farmers { farmer-address: (get farmer lease-data) }) ERR_FARMER_NOT_FOUND))
      (greenhouse-data (unwrap! (map-get? greenhouses { greenhouse-id: (get greenhouse-id lease-data) }) ERR_GREENHOUSE_NOT_FOUND))
    )
    (try! (as-contract (stx-transfer? (get amount collateral-data) tx-sender (get farmer lease-data))))
    
    (map-set collateral-deposits
      { lease-id: lease-id }
      (merge collateral-data { is-locked: false })
    )
    
    (map-set lease-agreements
      { lease-id: lease-id }
      (merge lease-data { is-active: false })
    )
    
    (map-set farmers
      { farmer-address: (get farmer lease-data) }
      (merge farmer-data {
        total-collateral-locked: (- (get total-collateral-locked farmer-data) (get amount collateral-data)),
        reputation-score: (+ (get reputation-score farmer-data) u10)
      })
    )
    
    (map-set greenhouses
      { greenhouse-id: (get greenhouse-id lease-data) }
      (merge greenhouse-data {
        is-available: true,
        total-leases-completed: (+ (get total-leases-completed greenhouse-data) u1)
      })
    )
    
    (map-set farmer-lease-history
      { farmer: (get farmer lease-data), lease-id: lease-id }
      {
        completed: true,
        on-time-payments: (get payments-made lease-data),
        late-payments: u0
      }
    )
    
    (ok true)
  )
)

(define-public (check-and-handle-default (lease-id uint))
  (let
    (
      (lease-data (unwrap! (map-get? lease-agreements { lease-id: lease-id }) ERR_LEASE_NOT_FOUND))
      (is-overdue (and
        (get is-active lease-data)
        (> block-height (+ (get next-payment-due-block lease-data) PAYMENT_GRACE_PERIOD_BLOCKS))
      ))
    )
    (asserts! (get is-active lease-data) ERR_LEASE_NOT_ACTIVE)
    (asserts! is-overdue ERR_PAYMENT_NOT_DUE)
    (asserts! (not (get is-defaulted lease-data)) ERR_ALREADY_DEFAULTED)
    
    (try! (liquidate-collateral lease-id))
    
    (ok true)
  )
)

(define-private (liquidate-collateral (lease-id uint))
  (let
    (
      (lease-data (unwrap! (map-get? lease-agreements { lease-id: lease-id }) ERR_LEASE_NOT_FOUND))
      (collateral-data (unwrap! (map-get? collateral-deposits { lease-id: lease-id }) ERR_LEASE_NOT_FOUND))
      (farmer-data (unwrap! (map-get? farmers { farmer-address: (get farmer lease-data) }) ERR_FARMER_NOT_FOUND))
      (greenhouse-data (unwrap! (map-get? greenhouses { greenhouse-id: (get greenhouse-id lease-data) }) ERR_GREENHOUSE_NOT_FOUND))
      (collateral-amount (get amount collateral-data))
    )
    (try! (as-contract (stx-transfer? collateral-amount tx-sender (get owner lease-data))))
    
    (map-set collateral-deposits
      { lease-id: lease-id }
      (merge collateral-data {
        is-locked: false,
        liquidation-amount: collateral-amount
      })
    )
    
    (map-set lease-agreements
      { lease-id: lease-id }
      (merge lease-data {
        is-active: false,
        is-defaulted: true
      })
    )
    
    (map-set farmers
      { farmer-address: (get farmer lease-data) }
      (merge farmer-data {
        total-collateral-locked: (- (get total-collateral-locked farmer-data) collateral-amount),
        reputation-score: (if (> (get reputation-score farmer-data) u20)
          (- (get reputation-score farmer-data) u20)
          u0
        )
      })
    )
    
    (map-set greenhouses
      { greenhouse-id: (get greenhouse-id lease-data) }
      (merge greenhouse-data { is-available: true })
    )
    
    (ok true)
  )
)

;; Admin functions
(define-public (pause-contract)
  (begin
    (asserts! (is-eq tx-sender (var-get platform-admin)) ERR_NOT_AUTHORIZED)
    (var-set contract-paused true)
    (ok true)
  )
)

(define-public (unpause-contract)
  (begin
    (asserts! (is-eq tx-sender (var-get platform-admin)) ERR_NOT_AUTHORIZED)
    (var-set contract-paused false)
    (ok true)
  )
)

(define-public (update-platform-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get platform-admin)) ERR_NOT_AUTHORIZED)
    (var-set platform-admin new-admin)
    (ok true)
  )
)

;; title: greenhouse-lease-platform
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

