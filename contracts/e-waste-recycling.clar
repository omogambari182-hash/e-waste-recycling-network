;; E-Waste Recycling Network Smart Contract
;; A blockchain-based system for rewarding verified electronic waste collection and recycling

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-not-active (err u105))
(define-constant err-already-verified (err u106))
(define-constant err-insufficient-balance (err u107))
(define-constant err-paused (err u108))

;; Device type constants
(define-constant device-smartphone u1)
(define-constant device-laptop u2)
(define-constant device-tablet u3)
(define-constant device-monitor u4)
(define-constant device-server u5)
(define-constant device-other u6)

;; Data Variables
(define-data-var base-reward-rate uint u100)
(define-data-var next-collection-point-id uint u1)
(define-data-var next-submission-id uint u1)
(define-data-var contract-paused bool false)
(define-data-var total-ewaste-collected uint u0)
(define-data-var total-rewards-distributed uint u0)

;; Data Maps

;; Collection Points Storage
(define-map collection-points
  uint
  {
    operator: principal,
    location: (string-ascii 100),
    capacity: uint,
    total-weight-processed: uint,
    active: bool,
    registration-block: uint,
    total-submissions: uint
  }
)

;; Recycler Profiles
(define-map recyclers
  principal
  {
    registration-block: uint,
    reputation-score: uint,
    total-submissions: uint,
    total-weight-submitted: uint,
    total-rewards-earned: uint,
    verified: bool,
    active: bool
  }
)

;; E-Waste Submissions
(define-map submissions
  uint
  {
    recycler: principal,
    collection-point-id: uint,
    device-type: uint,
    weight-grams: uint,
    has-hazardous-materials: bool,
    submission-block: uint,
    verified: bool,
    verified-by: (optional principal),
    verification-block: (optional uint),
    reward-amount: uint,
    approved: bool
  }
)

;; Validators
(define-map validators
  principal
  {
    active: bool,
    total-verifications: uint,
    added-block: uint
  }
)

;; Recycler Rewards Balance
(define-map recycler-balances
  principal
  uint
)

;; Collection Point Operator Mapping
(define-map operator-collection-points
  principal
  uint
)

;; Leaderboard tracking - monthly recyclers
(define-map monthly-leaderboard
  { month: uint, recycler: principal }
  uint
)

;; Device type multipliers (in basis points, 100 = 1.0x)
(define-map device-multipliers
  uint
  uint
)

;; Read-Only Functions

(define-read-only (get-collection-point (point-id uint))
  (ok (map-get? collection-points point-id))
)

(define-read-only (get-recycler (user principal))
  (ok (map-get? recyclers user))
)

(define-read-only (get-submission (submission-id uint))
  (ok (map-get? submissions submission-id))
)

(define-read-only (get-validator (validator principal))
  (ok (map-get? validators validator))
)

(define-read-only (get-recycler-balance (recycler principal))
  (ok (default-to u0 (map-get? recycler-balances recycler)))
)

(define-read-only (get-base-reward-rate)
  (ok (var-get base-reward-rate))
)

(define-read-only (get-total-ewaste-collected)
  (ok (var-get total-ewaste-collected))
)

(define-read-only (get-total-rewards-distributed)
  (ok (var-get total-rewards-distributed))
)

(define-read-only (is-contract-paused)
  (ok (var-get contract-paused))
)

(define-read-only (get-device-multiplier (device-type uint))
  (ok (default-to u100 (map-get? device-multipliers device-type)))
)

(define-read-only (calculate-reward (weight-grams uint) (device-type uint) (has-hazardous bool))
  (let
    (
      (base-rate (var-get base-reward-rate))
      (multiplier (default-to u100 (map-get? device-multipliers device-type)))
      (hazard-bonus (if has-hazardous u150 u100))
      (base-reward (* weight-grams base-rate))
      (with-multiplier (/ (* base-reward multiplier) u100))
      (final-reward (/ (* with-multiplier hazard-bonus) u100))
    )
    (ok final-reward)
  )
)

;; Administrative Functions

(define-public (initialize-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    ;; Set device multipliers
    (map-set device-multipliers device-smartphone u100)
    (map-set device-multipliers device-laptop u250)
    (map-set device-multipliers device-tablet u150)
    (map-set device-multipliers device-monitor u200)
    (map-set device-multipliers device-server u400)
    (map-set device-multipliers device-other u100)
    (ok true)
  )
)

(define-public (set-base-reward-rate (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-rate u0) err-invalid-input)
    (var-set base-reward-rate new-rate)
    (ok true)
  )
)

(define-public (set-device-multiplier (device-type uint) (multiplier uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> multiplier u0) err-invalid-input)
    (map-set device-multipliers device-type multiplier)
    (ok true)
  )
)

(define-public (add-validator (validator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? validators validator)) err-already-exists)
    (map-set validators validator {
      active: true,
      total-verifications: u0,
      added-block: stacks-block-height
    })
    (ok true)
  )
)

(define-public (remove-validator (validator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-some (map-get? validators validator)) err-not-found)
    (map-set validators validator
      (merge (unwrap-panic (map-get? validators validator))
        { active: false }
      )
    )
    (ok true)
  )
)

(define-public (pause-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-paused true)
    (ok true)
  )
)

(define-public (unpause-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-paused false)
    (ok true)
  )
)

;; Collection Point Functions

(define-public (register-collection-point (location (string-ascii 100)) (capacity uint))
  (let
    (
      (point-id (var-get next-collection-point-id))
    )
    (asserts! (not (var-get contract-paused)) err-paused)
    (asserts! (> capacity u0) err-invalid-input)
    (asserts! (> (len location) u0) err-invalid-input)
    (asserts! (is-none (map-get? operator-collection-points tx-sender)) err-already-exists)
    
    (map-set collection-points point-id {
      operator: tx-sender,
      location: location,
      capacity: capacity,
      total-weight-processed: u0,
      active: true,
      registration-block: stacks-block-height,
      total-submissions: u0
    })
    
    (map-set operator-collection-points tx-sender point-id)
    (var-set next-collection-point-id (+ point-id u1))
    (ok point-id)
  )
)

(define-public (update-collection-point-status (point-id uint) (active bool))
  (let
    (
      (point (unwrap! (map-get? collection-points point-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set collection-points point-id
      (merge point { active: active })
    )
    (ok true)
  )
)

(define-public (update-collection-point-capacity (point-id uint) (new-capacity uint))
  (let
    (
      (point (unwrap! (map-get? collection-points point-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get operator point)) err-unauthorized)
    (asserts! (> new-capacity u0) err-invalid-input)
    (map-set collection-points point-id
      (merge point { capacity: new-capacity })
    )
    (ok true)
  )
)

;; Recycler Functions

(define-public (register-recycler)
  (begin
    (asserts! (not (var-get contract-paused)) err-paused)
    (asserts! (is-none (map-get? recyclers tx-sender)) err-already-exists)
    
    (map-set recyclers tx-sender {
      registration-block: stacks-block-height,
      reputation-score: u100,
      total-submissions: u0,
      total-weight-submitted: u0,
      total-rewards-earned: u0,
      verified: true,
      active: true
    })
    
    (map-set recycler-balances tx-sender u0)
    (ok true)
  )
)

(define-public (submit-ewaste 
    (collection-point-id uint) 
    (device-type uint) 
    (weight-grams uint)
    (has-hazardous bool)
  )
  (let
    (
      (submission-id (var-get next-submission-id))
      (recycler-data (unwrap! (map-get? recyclers tx-sender) err-not-found))
      (collection-point (unwrap! (map-get? collection-points collection-point-id) err-not-found))
      (calculated-reward (unwrap-panic (calculate-reward weight-grams device-type has-hazardous)))
    )
    (asserts! (not (var-get contract-paused)) err-paused)
    (asserts! (get active recycler-data) err-not-active)
    (asserts! (get active collection-point) err-not-active)
    (asserts! (> weight-grams u0) err-invalid-input)
    (asserts! (<= device-type device-other) err-invalid-input)
    (asserts! (>= device-type device-smartphone) err-invalid-input)
    
    (map-set submissions submission-id {
      recycler: tx-sender,
      collection-point-id: collection-point-id,
      device-type: device-type,
      weight-grams: weight-grams,
      has-hazardous-materials: has-hazardous,
      submission-block: stacks-block-height,
      verified: false,
      verified-by: none,
      verification-block: none,
      reward-amount: calculated-reward,
      approved: false
    })
    
    (map-set recyclers tx-sender
      (merge recycler-data {
        total-submissions: (+ (get total-submissions recycler-data) u1)
      })
    )
    
    (var-set next-submission-id (+ submission-id u1))
    (ok submission-id)
  )
)

;; Validator Functions

(define-public (verify-submission (submission-id uint) (approved bool))
  (let
    (
      (submission (unwrap! (map-get? submissions submission-id) err-not-found))
      (validator-data (unwrap! (map-get? validators tx-sender) err-unauthorized))
      (recycler-data (unwrap! (map-get? recyclers (get recycler submission)) err-not-found))
      (collection-point (unwrap! (map-get? collection-points (get collection-point-id submission)) err-not-found))
      (reward (get reward-amount submission))
      (weight (get weight-grams submission))
    )
    (asserts! (not (var-get contract-paused)) err-paused)
    (asserts! (get active validator-data) err-unauthorized)
    (asserts! (not (get verified submission)) err-already-verified)
    
    ;; Update submission
    (map-set submissions submission-id
      (merge submission {
        verified: true,
        verified-by: (some tx-sender),
        verification-block: (some stacks-block-height),
        approved: approved
      })
    )
    
    ;; Update validator stats
    (map-set validators tx-sender
      (merge validator-data {
        total-verifications: (+ (get total-verifications validator-data) u1)
      })
    )
    
    ;; If approved, distribute rewards and update stats
    (if approved
      (begin
        ;; Update recycler balance
        (map-set recycler-balances (get recycler submission)
          (+ (default-to u0 (map-get? recycler-balances (get recycler submission))) reward)
        )
        
        ;; Update recycler stats
        (map-set recyclers (get recycler submission)
          (merge recycler-data {
            total-rewards-earned: (+ (get total-rewards-earned recycler-data) reward),
            total-weight-submitted: (+ (get total-weight-submitted recycler-data) weight),
            reputation-score: (+ (get reputation-score recycler-data) u10)
          })
        )
        
        ;; Update collection point stats
        (map-set collection-points (get collection-point-id submission)
          (merge collection-point {
            total-weight-processed: (+ (get total-weight-processed collection-point) weight),
            total-submissions: (+ (get total-submissions collection-point) u1)
          })
        )
        
        ;; Update global stats
        (var-set total-ewaste-collected (+ (var-get total-ewaste-collected) weight))
        (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) reward))
        (ok true)
      )
      (begin
        ;; Decrease reputation for rejected submission
        (map-set recyclers (get recycler submission)
          (merge recycler-data {
            reputation-score: (if (>= (get reputation-score recycler-data) u5)
              (- (get reputation-score recycler-data) u5)
              u0
            )
          })
        )
        (ok true)
      )
    )
  )
)

;; Withdrawal Functions

(define-public (withdraw-rewards (amount uint))
  (let
    (
      (balance (default-to u0 (map-get? recycler-balances tx-sender)))
    )
    (asserts! (not (var-get contract-paused)) err-paused)
    (asserts! (>= balance amount) err-insufficient-balance)
    (asserts! (> amount u0) err-invalid-input)
    
    (map-set recycler-balances tx-sender (- balance amount))
    (ok amount)
  )
)

;; Utility Functions

(define-public (update-recycler-status (recycler principal) (active bool))
  (let
    (
      (recycler-data (unwrap! (map-get? recyclers recycler) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set recyclers recycler
      (merge recycler-data { active: active })
    )
    (ok true)
  )
)

(define-read-only (get-recycler-stats (recycler principal))
  (let
    (
      (recycler-data (map-get? recyclers recycler))
      (balance (default-to u0 (map-get? recycler-balances recycler)))
    )
    (ok {
      profile: recycler-data,
      balance: balance
    })
  )
)

(define-read-only (get-collection-point-stats (point-id uint))
  (ok (map-get? collection-points point-id))
)

(define-read-only (get-submission-details (submission-id uint))
  (ok (map-get? submissions submission-id))
)

;; title: e-waste-recycling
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

