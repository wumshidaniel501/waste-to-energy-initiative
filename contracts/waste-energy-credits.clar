;; Waste-to-Energy Initiative Smart Contract
;; A blockchain system for converting community waste into tradeable energy credits

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-facility-not-found (err u102))
(define-constant err-facility-not-active (err u103))
(define-constant err-deposit-not-found (err u104))
(define-constant err-already-processed (err u105))
(define-constant err-insufficient-balance (err u106))
(define-constant err-invalid-amount (err u107))
(define-constant err-facility-already-registered (err u108))
(define-constant err-invalid-waste-type (err u109))
(define-constant err-capacity-exceeded (err u110))
(define-constant err-system-paused (err u111))

;; Waste type constants
(define-constant waste-type-organic u1)
(define-constant waste-type-plastic u2)
(define-constant waste-type-paper u3)
(define-constant waste-type-metal u4)
(define-constant waste-type-glass u5)
(define-constant waste-type-electronic u6)

;; Data Variables
(define-data-var total-credits-issued uint u0)
(define-data-var total-waste-processed uint u0)
(define-data-var total-energy-generated uint u0)
(define-data-var deposit-counter uint u0)
(define-data-var facility-counter uint u0)
(define-data-var system-paused bool false)
(define-data-var facility-commission-rate uint u10) ;; 10% commission for facilities

;; Data Maps

;; Credit balances for each participant
(define-map credit-balances
  principal
  uint
)

;; Waste processing facilities
(define-map facilities
  uint ;; facility-id
  {
    operator: principal,
    location-hash: (string-ascii 64),
    capacity-kg: uint,
    active: bool,
    total-processed: uint,
    total-energy-output: uint,
    registration-block: uint,
    verification-score: uint
  }
)

;; Facility operator lookup
(define-map facility-operators
  principal
  uint ;; facility-id
)

;; Waste deposits
(define-map waste-deposits
  uint ;; deposit-id
  {
    contributor: principal,
    facility-id: uint,
    waste-type: uint,
    weight-kg: uint,
    deposit-block: uint,
    processed: bool,
    verified: bool,
    credits-generated: uint,
    energy-output: uint
  }
)

;; Conversion rates for each waste type (credits per kg)
(define-map waste-conversion-rates
  uint ;; waste-type
  uint ;; credits per kg
)

;; Energy output rates (kWh per kg)
(define-map energy-output-rates
  uint ;; waste-type
  uint ;; kWh per kg (multiplied by 100 for decimals)
)

;; Credit transfer history
(define-map transfer-history
  uint ;; transfer-id
  {
    from: principal,
    to: principal,
    amount: uint,
    transfer-block: uint
  }
)

(define-data-var transfer-counter uint u0)

;; Initialize conversion rates
(map-set waste-conversion-rates waste-type-organic u50)
(map-set waste-conversion-rates waste-type-plastic u75)
(map-set waste-conversion-rates waste-type-paper u40)
(map-set waste-conversion-rates waste-type-metal u100)
(map-set waste-conversion-rates waste-type-glass u60)
(map-set waste-conversion-rates waste-type-electronic u150)

;; Initialize energy output rates (kWh * 100)
(map-set energy-output-rates waste-type-organic u120)
(map-set energy-output-rates waste-type-plastic u180)
(map-set energy-output-rates waste-type-paper u80)
(map-set energy-output-rates waste-type-metal u200)
(map-set energy-output-rates waste-type-glass u100)
(map-set energy-output-rates waste-type-electronic u250)

;; Read-only functions

(define-read-only (get-credit-balance (account principal))
  (default-to u0 (map-get? credit-balances account))
)

(define-read-only (get-facility-info (facility-id uint))
  (map-get? facilities facility-id)
)

(define-read-only (get-deposit-info (deposit-id uint))
  (map-get? waste-deposits deposit-id)
)

(define-read-only (get-conversion-rate (waste-type uint))
  (default-to u0 (map-get? waste-conversion-rates waste-type))
)

(define-read-only (get-energy-rate (waste-type uint))
  (default-to u0 (map-get? energy-output-rates waste-type))
)

(define-read-only (get-total-credits-issued)
  (var-get total-credits-issued)
)

(define-read-only (get-total-waste-processed)
  (var-get total-waste-processed)
)

(define-read-only (get-total-energy-generated)
  (var-get total-energy-generated)
)

(define-read-only (get-system-status)
  {
    paused: (var-get system-paused),
    total-credits: (var-get total-credits-issued),
    total-waste: (var-get total-waste-processed),
    total-energy: (var-get total-energy-generated),
    total-deposits: (var-get deposit-counter),
    total-facilities: (var-get facility-counter)
  }
)

(define-read-only (get-facility-by-operator (operator principal))
  (map-get? facility-operators operator)
)

(define-read-only (calculate-credits (waste-type uint) (weight-kg uint))
  (let
    (
      (rate (get-conversion-rate waste-type))
    )
    (* rate weight-kg)
  )
)

(define-read-only (calculate-energy (waste-type uint) (weight-kg uint))
  (let
    (
      (rate (get-energy-rate waste-type))
    )
    (* rate weight-kg)
  )
)

;; Private functions

(define-private (is-valid-waste-type (waste-type uint))
  (and
    (>= waste-type waste-type-organic)
    (<= waste-type waste-type-electronic)
  )
)

(define-private (add-credits (account principal) (amount uint))
  (begin
    (let
      (
        (current-balance (get-credit-balance account))
      )
      (map-set credit-balances account (+ current-balance amount))
      (var-set total-credits-issued (+ (var-get total-credits-issued) amount))
    )
    (ok true)
  )
)

(define-private (subtract-credits (account principal) (amount uint))
  (let
    (
      (current-balance (get-credit-balance account))
    )
    (asserts! (>= current-balance amount) err-insufficient-balance)
    (map-set credit-balances account (- current-balance amount))
    (ok true)
  )
)

;; Public functions

;; Register a new waste processing facility
(define-public (register-facility (location-hash (string-ascii 64)) (capacity-kg uint))
  (let
    (
      (new-facility-id (+ (var-get facility-counter) u1))
      (existing-facility (map-get? facility-operators tx-sender))
    )
    (asserts! (is-none existing-facility) err-facility-already-registered)
    (asserts! (> capacity-kg u0) err-invalid-amount)
    (asserts! (not (var-get system-paused)) err-system-paused)
    
    (map-set facilities new-facility-id
      {
        operator: tx-sender,
        location-hash: location-hash,
        capacity-kg: capacity-kg,
        active: true,
        total-processed: u0,
        total-energy-output: u0,
        registration-block: stacks-block-height,
        verification-score: u100
      }
    )
    
    (map-set facility-operators tx-sender new-facility-id)
    (var-set facility-counter new-facility-id)
    (ok new-facility-id)
  )
)

;; Submit a waste deposit
(define-public (submit-waste-deposit (facility-id uint) (waste-type uint) (weight-kg uint))
  (let
    (
      (facility (unwrap! (map-get? facilities facility-id) err-facility-not-found))
      (new-deposit-id (+ (var-get deposit-counter) u1))
    )
    (asserts! (get active facility) err-facility-not-active)
    (asserts! (is-valid-waste-type waste-type) err-invalid-waste-type)
    (asserts! (> weight-kg u0) err-invalid-amount)
    (asserts! (not (var-get system-paused)) err-system-paused)
    
    ;; Check facility capacity
    (asserts! 
      (<= (+ (get total-processed facility) weight-kg) (get capacity-kg facility))
      err-capacity-exceeded
    )
    
    (map-set waste-deposits new-deposit-id
      {
        contributor: tx-sender,
        facility-id: facility-id,
        waste-type: waste-type,
        weight-kg: weight-kg,
        deposit-block: stacks-block-height,
        processed: false,
        verified: false,
        credits-generated: u0,
        energy-output: u0
      }
    )
    
    (var-set deposit-counter new-deposit-id)
    (ok new-deposit-id)
  )
)

;; Process a waste deposit and generate credits
(define-public (process-waste-deposit (deposit-id uint))
  (let
    (
      (deposit (unwrap! (map-get? waste-deposits deposit-id) err-deposit-not-found))
      (facility (unwrap! (map-get? facilities (get facility-id deposit)) err-facility-not-found))
      (credits (calculate-credits (get waste-type deposit) (get weight-kg deposit)))
      (energy (calculate-energy (get waste-type deposit) (get weight-kg deposit)))
      (facility-commission (/ (* credits (var-get facility-commission-rate)) u100))
      (contributor-credits (- credits facility-commission))
      (contributor-balance (get-credit-balance (get contributor deposit)))
      (operator-balance (get-credit-balance (get operator facility)))
    )
    (asserts! (is-eq tx-sender (get operator facility)) err-not-authorized)
    (asserts! (not (get processed deposit)) err-already-processed)
    (asserts! (not (var-get system-paused)) err-system-paused)
    
    ;; Update deposit record
    (map-set waste-deposits deposit-id
      (merge deposit
        {
          processed: true,
          verified: true,
          credits-generated: credits,
          energy-output: energy
        }
      )
    )
    
    ;; Update facility stats
    (map-set facilities (get facility-id deposit)
      (merge facility
        {
          total-processed: (+ (get total-processed facility) (get weight-kg deposit)),
          total-energy-output: (+ (get total-energy-output facility) energy)
        }
      )
    )
    
    ;; Distribute credits directly
    (map-set credit-balances (get contributor deposit) (+ contributor-balance contributor-credits))
    (map-set credit-balances (get operator facility) (+ operator-balance facility-commission))
    
    ;; Update global stats
    (var-set total-credits-issued (+ (var-get total-credits-issued) credits))
    (var-set total-waste-processed (+ (var-get total-waste-processed) (get weight-kg deposit)))
    (var-set total-energy-generated (+ (var-get total-energy-generated) energy))
    
    (ok credits)
  )
)

;; Transfer credits between accounts
(define-public (transfer-credits (recipient principal) (amount uint))
  (let
    (
      (sender-balance (get-credit-balance tx-sender))
      (recipient-balance (get-credit-balance recipient))
      (new-transfer-id (+ (var-get transfer-counter) u1))
    )
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (>= sender-balance amount) err-insufficient-balance)
    (asserts! (not (var-get system-paused)) err-system-paused)
    
    ;; Update balances
    (map-set credit-balances tx-sender (- sender-balance amount))
    (map-set credit-balances recipient (+ recipient-balance amount))
    
    ;; Record transfer
    (map-set transfer-history new-transfer-id
      {
        from: tx-sender,
        to: recipient,
        amount: amount,
        transfer-block: stacks-block-height
      }
    )
    
    (var-set transfer-counter new-transfer-id)
    (ok true)
  )
)

;; Admin: Update conversion rate
(define-public (update-conversion-rate (waste-type uint) (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-valid-waste-type waste-type) err-invalid-waste-type)
    (asserts! (> new-rate u0) err-invalid-amount)
    
    (map-set waste-conversion-rates waste-type new-rate)
    (ok true)
  )
)

;; Admin: Update energy output rate
(define-public (update-energy-rate (waste-type uint) (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-valid-waste-type waste-type) err-invalid-waste-type)
    (asserts! (> new-rate u0) err-invalid-amount)
    
    (map-set energy-output-rates waste-type new-rate)
    (ok true)
  )
)

;; Admin: Toggle facility active status
(define-public (toggle-facility-status (facility-id uint))
  (let
    (
      (facility (unwrap! (map-get? facilities facility-id) err-facility-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set facilities facility-id
      (merge facility { active: (not (get active facility)) })
    )
    (ok true)
  )
)

;; Admin: Update facility capacity
(define-public (update-facility-capacity (facility-id uint) (new-capacity uint))
  (let
    (
      (facility (unwrap! (map-get? facilities facility-id) err-facility-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-capacity u0) err-invalid-amount)
    
    (map-set facilities facility-id
      (merge facility { capacity-kg: new-capacity })
    )
    (ok true)
  )
)

;; Admin: Update facility verification score
(define-public (update-verification-score (facility-id uint) (score uint))
  (let
    (
      (facility (unwrap! (map-get? facilities facility-id) err-facility-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= score u100) err-invalid-amount)
    
    (map-set facilities facility-id
      (merge facility { verification-score: score })
    )
    (ok true)
  )
)

;; Admin: Update facility commission rate
(define-public (update-commission-rate (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-rate u50) err-invalid-amount) ;; Max 50%
    
    (var-set facility-commission-rate new-rate)
    (ok true)
  )
)

;; Admin: Pause/unpause system
(define-public (toggle-system-pause)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set system-paused (not (var-get system-paused)))
    (ok true)
  )
)

;; Admin: Emergency credit adjustment
(define-public (emergency-credit-adjustment (account principal) (amount uint) (add bool))
  (let
    (
      (current-balance (get-credit-balance account))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (if add
      (begin
        (map-set credit-balances account (+ current-balance amount))
        (var-set total-credits-issued (+ (var-get total-credits-issued) amount))
        (ok true)
      )
      (begin
        (asserts! (>= current-balance amount) err-insufficient-balance)
        (map-set credit-balances account (- current-balance amount))
        (ok true)
      )
    )
  )
)

;; title: waste-energy-credits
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

