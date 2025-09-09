;; Cleat Options Trading Platform
;; A comprehensive smart contract for American and European options trading

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u1))
(define-constant ERR_INVALID_OPTION (err u2))
(define-constant ERR_INSUFFICIENT_BALANCE (err u3))
(define-constant ERR_OPTION_EXPIRED (err u4))
(define-constant ERR_OPTION_NOT_EXPIRED (err u5))
(define-constant ERR_ALREADY_EXERCISED (err u6))
(define-constant ERR_INVALID_PREMIUM (err u7))
(define-constant ERR_INVALID_STRIKE (err u8))
(define-constant ERR_INVALID_EXPIRY (err u9))
(define-constant ERR_OPTION_NOT_FOUND (err u10))
(define-constant ERR_INSUFFICIENT_COLLATERAL (err u11))
(define-constant ERR_AMERICAN_ONLY (err u12))

;; Option types
(define-constant CALL u1)
(define-constant PUT u2)
(define-constant AMERICAN u1)
(define-constant EUROPEAN u2)

;; Scaling factor for premium calculations (6 decimal places)
(define-constant PRECISION u1000000)

;; Data Variables
(define-data-var next-option-id uint u1)
(define-data-var platform-fee uint u1000) ;; 0.1% fee (1000/1000000)

;; Data Maps
(define-map options
  uint
  {
    seller: principal,
    buyer: (optional principal),
    underlying-asset: (string-ascii 10),
    option-type: uint, ;; CALL or PUT
    exercise-type: uint, ;; AMERICAN or EUROPEAN
    strike-price: uint,
    premium: uint,
    expiry-height: uint,
    quantity: uint,
    is-exercised: bool,
    collateral-locked: uint
  })

(define-map user-options principal (list 100 uint))
(define-map collateral-pool principal uint)

;; Read-only functions

;; Get option details
(define-read-only (get-option (option-id uint))
  (map-get? options option-id))

;; Get user's options
(define-read-only (get-user-options (user principal))
  (default-to (list) (map-get? user-options user)))

;; Get user's collateral balance
(define-read-only (get-collateral-balance (user principal))
  (default-to u0 (map-get? collateral-pool user)))

;; Check if option is expired
(define-read-only (is-option-expired (option-id uint))
  (match (map-get? options option-id)
    option-data (>= stacks-block-height (get expiry-height option-data))
    false))

;; Black-Scholes approximation for premium calculation
;; Simplified model for demonstration - in production, use oracle data
(define-read-only (calculate-premium 
  (spot-price uint)
  (strike-price uint)
  (time-to-expiry uint)
  (volatility uint)
  (option-type uint))
  (let (
    (moneyness (if (is-eq option-type CALL)
                   (/ (* spot-price PRECISION) strike-price)
                   (/ (* strike-price PRECISION) spot-price)))
    (time-factor (/ (* time-to-expiry PRECISION) u52560)) ;; Blocks per year approximation
    (vol-factor (/ (* volatility volatility) u10000)) ;; Volatility squared
    (intrinsic (if (is-eq option-type CALL)
                   (if (> spot-price strike-price)
                       (- spot-price strike-price)
                       u0)
                   (if (> strike-price spot-price)
                       (- strike-price spot-price)
                       u0)))
    (time-value (/ (* (- moneyness PRECISION) time-factor vol-factor) PRECISION))
  )
  (+ intrinsic time-value)))

;; Public functions

;; Create a new option
(define-public (create-option
  (underlying-asset (string-ascii 10))
  (option-type uint)
  (exercise-type uint)
  (strike-price uint)
  (premium uint)
  (expiry-height uint)
  (quantity uint))
  (let (
    (option-id (var-get next-option-id))
    (current-height stacks-block-height)
    (collateral-needed (calculate-collateral-requirement option-type strike-price quantity))
  )
  ;; Validation checks
  (asserts! (or (is-eq option-type CALL) (is-eq option-type PUT)) ERR_INVALID_OPTION)
  (asserts! (or (is-eq exercise-type AMERICAN) (is-eq exercise-type EUROPEAN)) ERR_INVALID_OPTION)
  (asserts! (> strike-price u0) ERR_INVALID_STRIKE)
  (asserts! (> premium u0) ERR_INVALID_PREMIUM)
  (asserts! (> expiry-height current-height) ERR_INVALID_EXPIRY)
  (asserts! (> quantity u0) ERR_INVALID_OPTION)
  (asserts! (>= (get-collateral-balance tx-sender) collateral-needed) ERR_INSUFFICIENT_COLLATERAL)
  
  ;; Lock collateral
  (map-set collateral-pool tx-sender 
    (- (get-collateral-balance tx-sender) collateral-needed))
  
  ;; Create option
  (map-set options option-id
    {
      seller: tx-sender,
      buyer: none,
      underlying-asset: underlying-asset,
      option-type: option-type,
      exercise-type: exercise-type,
      strike-price: strike-price,
      premium: premium,
      expiry-height: expiry-height,
      quantity: quantity,
      is-exercised: false,
      collateral-locked: collateral-needed
    })
  
  ;; Update user options list
  (map-set user-options tx-sender
    (unwrap! (as-max-len? (append (get-user-options tx-sender) option-id) u100) ERR_INVALID_OPTION))
  
  ;; Increment option ID counter
  (var-set next-option-id (+ option-id u1))
  
  (ok option-id)))

;; Buy an option
(define-public (buy-option (option-id uint))
  (match (map-get? options option-id)
    option-data
    (begin
      ;; Validation checks
      (asserts! (is-none (get buyer option-data)) ERR_UNAUTHORIZED)
      (asserts! (not (get is-exercised option-data)) ERR_ALREADY_EXERCISED)
      (asserts! (< stacks-block-height (get expiry-height option-data)) ERR_OPTION_EXPIRED)
      (asserts! (>= (get-collateral-balance tx-sender) (get premium option-data)) ERR_INSUFFICIENT_BALANCE)
      
      ;; Transfer premium from buyer to seller
      (map-set collateral-pool tx-sender
        (- (get-collateral-balance tx-sender) (get premium option-data)))
      (map-set collateral-pool (get seller option-data)
        (+ (get-collateral-balance (get seller option-data)) 
           (- (get premium option-data) (/ (* (get premium option-data) (var-get platform-fee)) PRECISION))))
      
      ;; Update option with buyer
      (map-set options option-id
        (merge option-data { buyer: (some tx-sender) }))
      
      ;; Add to buyer's options list
      (map-set user-options tx-sender
        (unwrap! (as-max-len? (append (get-user-options tx-sender) option-id) u100) ERR_INVALID_OPTION))
      
      (ok true))
    ERR_OPTION_NOT_FOUND))

;; Exercise an option (American can be exercised anytime, European only at expiry)
(define-public (exercise-option (option-id uint))
  (match (map-get? options option-id)
    option-data
    (let (
      (buyer (unwrap! (get buyer option-data) ERR_UNAUTHORIZED))
      (is-american (is-eq (get exercise-type option-data) AMERICAN))
      (is-expired (>= stacks-block-height (get expiry-height option-data)))
    )
    ;; Validation checks
    (asserts! (is-eq tx-sender buyer) ERR_UNAUTHORIZED)
    (asserts! (not (get is-exercised option-data)) ERR_ALREADY_EXERCISED)
    (asserts! (or is-american is-expired) (if is-american ERR_OPTION_EXPIRED ERR_OPTION_NOT_EXPIRED))
    (asserts! (< stacks-block-height (get expiry-height option-data)) ERR_OPTION_EXPIRED)
    
    ;; Calculate exercise value and execute
    (let (
      (exercise-value (calculate-exercise-value option-data))
      (seller (get seller option-data))
    )
    (if (> exercise-value u0)
      (begin
        ;; Transfer exercise payment
        (map-set collateral-pool seller
          (- (get-collateral-balance seller) exercise-value))
        (map-set collateral-pool buyer
          (+ (get-collateral-balance buyer) exercise-value))
        
        ;; Mark as exercised
        (map-set options option-id
          (merge option-data { is-exercised: true }))
        
        (ok exercise-value))
      (ok u0))))
    ERR_OPTION_NOT_FOUND))

;; Settle expired options and release collateral
(define-public (settle-expired-option (option-id uint))
  (match (map-get? options option-id)
    option-data
    (begin
      ;; Validation checks
      (asserts! (>= stacks-block-height (get expiry-height option-data)) ERR_OPTION_NOT_EXPIRED)
      (asserts! (not (get is-exercised option-data)) ERR_ALREADY_EXERCISED)
      
      ;; For European options at expiry, auto-exercise if profitable
      (let (
        (exercise-value (calculate-exercise-value option-data))
        (seller (get seller option-data))
        (buyer-opt (get buyer option-data))
      )
      (if (and (is-some buyer-opt) (> exercise-value u0) (is-eq (get exercise-type option-data) EUROPEAN))
        (let ((buyer (unwrap-panic buyer-opt)))
          ;; Auto-exercise profitable European option
          (map-set collateral-pool seller
            (- (get-collateral-balance seller) exercise-value))
          (map-set collateral-pool buyer
            (+ (get-collateral-balance buyer) exercise-value)))
        ;; Return collateral to seller for non-exercised options
        (map-set collateral-pool seller
          (+ (get-collateral-balance seller) (get collateral-locked option-data))))
      
      ;; Mark as exercised/settled
      (map-set options option-id
        (merge option-data { is-exercised: true }))
      
      (ok true)))
    ERR_OPTION_NOT_FOUND))

;; Deposit collateral
(define-public (deposit-collateral (amount uint))
  (begin
    (asserts! (> amount u0) ERR_INVALID_OPTION)
    ;; In a real implementation, this would transfer STX or other tokens
    ;; For this demo, we'll just update the collateral balance
    (map-set collateral-pool tx-sender
      (+ (get-collateral-balance tx-sender) amount))
    (ok true)))

;; Withdraw collateral
(define-public (withdraw-collateral (amount uint))
  (begin
    (asserts! (> amount u0) ERR_INVALID_OPTION)
    (asserts! (>= (get-collateral-balance tx-sender) amount) ERR_INSUFFICIENT_BALANCE)
    ;; In a real implementation, this would transfer STX or other tokens
    (map-set collateral-pool tx-sender
      (- (get-collateral-balance tx-sender) amount))
    (ok true)))

;; Private functions

;; Calculate collateral requirement for option creation
(define-private (calculate-collateral-requirement (option-type uint) (strike-price uint) (quantity uint))
  (if (is-eq option-type CALL)
    ;; For calls, collateral is the underlying quantity * spot price (simplified)
    (* quantity strike-price)
    ;; For puts, collateral is strike price * quantity
    (* strike-price quantity)))

;; Calculate exercise value for an option
(define-private (calculate-exercise-value (option-data { seller: principal, buyer: (optional principal), underlying-asset: (string-ascii 10), option-type: uint, exercise-type: uint, strike-price: uint, premium: uint, expiry-height: uint, quantity: uint, is-exercised: bool, collateral-locked: uint }))
  (let (
    ;; In a real implementation, this would fetch current price from oracle
    ;; For demo, we'll use a mock current price based on strike
    (current-price (+ (get strike-price option-data) u100))
    (strike (get strike-price option-data))
    (qty (get quantity option-data))
  )
  (if (is-eq (get option-type option-data) CALL)
    ;; Call option: max(current_price - strike, 0) * quantity
    (if (> current-price strike)
        (* (- current-price strike) qty)
        u0)
    ;; Put option: max(strike - current_price, 0) * quantity
    (if (> strike current-price)
        (* (- strike current-price) qty)
        u0))))

;; Admin function to update platform fee
(define-public (update-platform-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= new-fee u50000) ERR_INVALID_OPTION) ;; Max 5% fee
    (var-set platform-fee new-fee)
    (ok true)))

;; Get current platform fee
(define-read-only (get-platform-fee)
  (var-get platform-fee))

;; Get next option ID
(define-read-only (get-next-option-id)
  (var-get next-option-id))