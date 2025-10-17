;; Automated Tax Rebate Processor
;; A blockchain-based system for calculating, processing, and distributing tax rebates 
;; to eligible taxpayers based on income brackets and historical tax payments

(define-constant contract-deployer tx-sender)

;; Error codes for various failure scenarios
(define-constant ERR-UNAUTHORIZED-ACCESS (err u100))
(define-constant ERR-AMOUNT-BELOW-MINIMUM (err u101))
(define-constant ERR-POOL-FUNDS-DEPLETED (err u102))
(define-constant ERR-REBATE-ALREADY-WITHDRAWN (err u103))
(define-constant ERR-TAXPAYER-INELIGIBLE (err u104))
(define-constant ERR-YEAR-OUT-OF-RANGE (err u105))
(define-constant ERR-CLAIM-PERIOD-EXPIRED (err u106))
(define-constant ERR-PERCENTAGE-EXCEEDS-LIMIT (err u107))
(define-constant ERR-ARITHMETIC-OVERFLOW (err u108))
(define-constant ERR-INCOME-OUT-OF-BOUNDS (err u109))
(define-constant ERR-TAXPAYER-RECORD-MISSING (err u110))
(define-constant ERR-INVALID-ADDRESS (err u111))
(define-constant ERR-BRACKET-INDEX-INVALID (err u112))

;; Validation constraints for input parameters
(define-constant earliest-supported-year u2020)
(define-constant latest-supported-year u2030)
(define-constant maximum-rebate-rate u50)
(define-constant minimum-annual-income u0)
(define-constant maximum-annual-income u100000000)
(define-constant claim-expiration-blocks u5256000)
(define-constant highest-bracket-index u10)
(define-constant lowest-bracket-index u1)

;; Contract state variables tracking system-wide data
(define-data-var total-contract-holdings uint u0)
(define-data-var cumulative-rebates-paid uint u0)
(define-data-var active-fiscal-year uint u2024)
(define-data-var available-rebate-pool uint u0)
(define-data-var system-operations-paused bool false)

;; Map storing individual taxpayer financial information and eligibility
(define-map registered-taxpayer-records
  { wallet-address: principal }
  {
    yearly-gross-income: uint,
    total-taxes-paid: uint,
    applicable-rebate-rate: uint,
    qualification-status: bool,
    record-last-modified: uint
  }
)

;; Map tracking rebate claims by taxpayer and fiscal year
(define-map taxpayer-rebate-claims
  { wallet-address: principal, fiscal-year: uint }
  {
    calculated-rebate-amount: uint,
    distribution-completed: bool,
    claim-creation-block: uint,
    claim-expiration-block: uint,
    tax-payment-basis: uint
  }
)

;; Map defining income bracket configurations for rebate calculations
(define-map income-bracket-definitions
  { bracket-index: uint }
  {
    income-floor: uint,
    income-ceiling: uint,
    rebate-rate: uint,
    bracket-enabled: bool
  }
)

;; Map storing authorized administrator addresses
(define-map system-administrator-list
  { admin-wallet: principal }
  { has-authorization: bool }
)

;; Validates that a principal address is not a null or invalid address
(define-private (validate-principal-address (address-to-verify principal))
  (not (is-eq address-to-verify 'SP000000000000000000002Q6VF78))
)

;; Ensures bracket index falls within acceptable range
(define-private (validate-bracket-index (index-value uint))
  (and (>= index-value lowest-bracket-index) (<= index-value highest-bracket-index))
)

;; Verifies fiscal year is within supported date range
(define-private (validate-fiscal-year (year-value uint))
  (and (>= year-value earliest-supported-year) (<= year-value latest-supported-year))
)

;; Confirms income amount is within allowable bounds
(define-private (validate-income-amount (income-value uint))
  (and (>= income-value minimum-annual-income) (<= income-value maximum-annual-income))
)

;; Checks that rebate percentage does not exceed maximum threshold
(define-private (validate-rebate-percentage (rate-value uint))
  (<= rate-value maximum-rebate-rate)
)

;; Confirms transaction sender is the contract deployer
(define-private (verify-contract-owner)
  (is-eq tx-sender contract-deployer)
)

;; Checks if sender has administrative privileges
(define-private (verify-admin-privileges)
  (or (verify-contract-owner)
      (default-to false (get has-authorization (map-get? system-administrator-list { admin-wallet: tx-sender }))))
)

;; Grants administrative access to a new address
(define-public (grant-administrator-role (new-admin-wallet principal))
  (begin
    (asserts! (verify-contract-owner) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (validate-principal-address new-admin-wallet) ERR-INVALID-ADDRESS)
    (ok (map-set system-administrator-list { admin-wallet: new-admin-wallet } { has-authorization: true }))
  )
)

;; Revokes administrative access from an address
(define-public (revoke-administrator-role (admin-wallet principal))
  (begin
    (asserts! (verify-contract-owner) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (validate-principal-address admin-wallet) ERR-INVALID-ADDRESS)
    (ok (map-delete system-administrator-list { admin-wallet: admin-wallet }))
  )
)

;; Toggles emergency pause state for system operations
(define-public (switch-emergency-pause-state)
  (begin
    (asserts! (verify-admin-privileges) ERR-UNAUTHORIZED-ACCESS)
    (ok (var-set system-operations-paused (not (var-get system-operations-paused))))
  )
)

;; Verifies system is not in emergency pause mode
(define-private (ensure-system-operational)
  (not (var-get system-operations-paused))
)

;; Determines appropriate rebate percentage based on income level
(define-private (determine-rebate-rate-by-income (income-amount uint))
  (let (
    (first-bracket (map-get? income-bracket-definitions { bracket-index: u1 }))
    (second-bracket (map-get? income-bracket-definitions { bracket-index: u2 }))
    (third-bracket (map-get? income-bracket-definitions { bracket-index: u3 }))
    (fourth-bracket (map-get? income-bracket-definitions { bracket-index: u4 }))
    (fifth-bracket (map-get? income-bracket-definitions { bracket-index: u5 }))
  )
    (if (and (is-some first-bracket)
             (get bracket-enabled (unwrap-panic first-bracket))
             (>= income-amount (get income-floor (unwrap-panic first-bracket)))
             (<= income-amount (get income-ceiling (unwrap-panic first-bracket))))
      (get rebate-rate (unwrap-panic first-bracket))
      (if (and (is-some second-bracket)
               (get bracket-enabled (unwrap-panic second-bracket))
               (>= income-amount (get income-floor (unwrap-panic second-bracket)))
               (<= income-amount (get income-ceiling (unwrap-panic second-bracket))))
        (get rebate-rate (unwrap-panic second-bracket))
        (if (and (is-some third-bracket)
                 (get bracket-enabled (unwrap-panic third-bracket))
                 (>= income-amount (get income-floor (unwrap-panic third-bracket)))
                 (<= income-amount (get income-ceiling (unwrap-panic third-bracket))))
          (get rebate-rate (unwrap-panic third-bracket))
          (if (and (is-some fourth-bracket)
                   (get bracket-enabled (unwrap-panic fourth-bracket))
                   (>= income-amount (get income-floor (unwrap-panic fourth-bracket)))
                   (<= income-amount (get income-ceiling (unwrap-panic fourth-bracket))))
            (get rebate-rate (unwrap-panic fourth-bracket))
            (if (and (is-some fifth-bracket)
                     (get bracket-enabled (unwrap-panic fifth-bracket))
                     (>= income-amount (get income-floor (unwrap-panic fifth-bracket)))
                     (<= income-amount (get income-ceiling (unwrap-panic fifth-bracket))))
              (get rebate-rate (unwrap-panic fifth-bracket))
              u0)))))
  )
)

;; Calculates rebate amount from tax paid and applicable rate
(define-private (compute-rebate-from-tax-and-rate (taxes-paid uint) (rate-percentage uint))
  (let ((computed-result (/ (* taxes-paid rate-percentage) u100)))
    (if (> computed-result maximum-annual-income)
      ERR-ARITHMETIC-OVERFLOW
      (ok computed-result))
  )
)

;; Configures or updates an income bracket definition
(define-public (configure-income-bracket
  (bracket-id uint)
  (lower-income-bound uint)
  (upper-income-bound uint)
  (bracket-rebate-rate uint))
  (begin
    (asserts! (verify-admin-privileges) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (ensure-system-operational) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (validate-bracket-index bracket-id) ERR-BRACKET-INDEX-INVALID)
    (asserts! (validate-rebate-percentage bracket-rebate-rate) ERR-PERCENTAGE-EXCEEDS-LIMIT)
    (asserts! (<= lower-income-bound upper-income-bound) ERR-AMOUNT-BELOW-MINIMUM)
    (asserts! (validate-income-amount lower-income-bound) ERR-INCOME-OUT-OF-BOUNDS)
    (asserts! (validate-income-amount upper-income-bound) ERR-INCOME-OUT-OF-BOUNDS)
    (ok (map-set income-bracket-definitions
      { bracket-index: bracket-id }
      {
        income-floor: lower-income-bound,
        income-ceiling: upper-income-bound,
        rebate-rate: bracket-rebate-rate,
        bracket-enabled: true
      }))
  )
)

;; Disables a specific income bracket from calculations
(define-public (disable-income-bracket (bracket-id uint))
  (begin
    (asserts! (verify-admin-privileges) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (ensure-system-operational) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (validate-bracket-index bracket-id) ERR-BRACKET-INDEX-INVALID)
    (match (map-get? income-bracket-definitions { bracket-index: bracket-id })
      existing-bracket (ok (map-set income-bracket-definitions
        { bracket-index: bracket-id }
        (merge existing-bracket { bracket-enabled: false })))
      ERR-TAXPAYER-INELIGIBLE
    )
  )
)

;; Registers a new taxpayer with their financial information
(define-public (enroll-taxpayer-record
  (taxpayer-wallet principal)
  (gross-annual-income uint)
  (annual-tax-paid uint))
  (begin
    (asserts! (verify-admin-privileges) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (ensure-system-operational) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (validate-principal-address taxpayer-wallet) ERR-INVALID-ADDRESS)
    (asserts! (validate-income-amount gross-annual-income) ERR-INCOME-OUT-OF-BOUNDS)
    (asserts! (> annual-tax-paid u0) ERR-AMOUNT-BELOW-MINIMUM)
    (let ((calculated-rate (determine-rebate-rate-by-income gross-annual-income)))
      (ok (map-set registered-taxpayer-records
        { wallet-address: taxpayer-wallet }
        {
          yearly-gross-income: gross-annual-income,
          total-taxes-paid: annual-tax-paid,
          applicable-rebate-rate: calculated-rate,
          qualification-status: true,
          record-last-modified: stacks-block-height
        }))
    )
  )
)

;; Updates existing taxpayer financial information
(define-public (modify-taxpayer-record
  (taxpayer-wallet principal)
  (updated-annual-income uint)
  (updated-tax-paid uint))
  (begin
    (asserts! (verify-admin-privileges) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (ensure-system-operational) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (validate-principal-address taxpayer-wallet) ERR-INVALID-ADDRESS)
    (asserts! (validate-income-amount updated-annual-income) ERR-INCOME-OUT-OF-BOUNDS)
    (asserts! (> updated-tax-paid u0) ERR-AMOUNT-BELOW-MINIMUM)
    (match (map-get? registered-taxpayer-records { wallet-address: taxpayer-wallet })
      current-record
        (let ((recalculated-rate (determine-rebate-rate-by-income updated-annual-income)))
          (ok (map-set registered-taxpayer-records
            { wallet-address: taxpayer-wallet }
            (merge current-record {
              yearly-gross-income: updated-annual-income,
              total-taxes-paid: updated-tax-paid,
              applicable-rebate-rate: recalculated-rate,
              record-last-modified: stacks-block-height
            }))))
      ERR-TAXPAYER-RECORD-MISSING
    )
  )
)

;; Calculates and records a rebate claim for a taxpayer
(define-public (calculate-taxpayer-rebate (taxpayer-wallet principal) (claim-fiscal-year uint))
  (begin
    (asserts! (verify-admin-privileges) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (ensure-system-operational) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (validate-principal-address taxpayer-wallet) ERR-INVALID-ADDRESS)
    (asserts! (validate-fiscal-year claim-fiscal-year) ERR-YEAR-OUT-OF-RANGE)
    (match (map-get? registered-taxpayer-records { wallet-address: taxpayer-wallet })
      taxpayer-information
        (begin
          (asserts! (get qualification-status taxpayer-information) ERR-TAXPAYER-INELIGIBLE)
          (match (map-get? taxpayer-rebate-claims { wallet-address: taxpayer-wallet, fiscal-year: claim-fiscal-year })
            prior-claim
              (if (get distribution-completed prior-claim)
                ERR-REBATE-ALREADY-WITHDRAWN
                (execute-rebate-calculation taxpayer-wallet taxpayer-information claim-fiscal-year))
            (execute-rebate-calculation taxpayer-wallet taxpayer-information claim-fiscal-year)
          )
        )
      ERR-TAXPAYER-RECORD-MISSING
    )
  )
)

;; Helper function to complete rebate calculation and record claim
(define-private (execute-rebate-calculation
  (taxpayer-wallet principal)
  (taxpayer-info (tuple (yearly-gross-income uint) (total-taxes-paid uint) (applicable-rebate-rate uint) (qualification-status bool) (record-last-modified uint)))
  (claim-fiscal-year uint))
  (let (
    (rebate-computation (compute-rebate-from-tax-and-rate
      (get total-taxes-paid taxpayer-info)
      (get applicable-rebate-rate taxpayer-info)))
    (expiration-block (+ stacks-block-height claim-expiration-blocks))
  )
    (match rebate-computation
      calculated-amount
        (begin
          (asserts! (<= calculated-amount (var-get available-rebate-pool)) ERR-POOL-FUNDS-DEPLETED)
          (map-set taxpayer-rebate-claims
            { wallet-address: taxpayer-wallet, fiscal-year: claim-fiscal-year }
            {
              calculated-rebate-amount: calculated-amount,
              distribution-completed: false,
              claim-creation-block: stacks-block-height,
              claim-expiration-block: expiration-block,
              tax-payment-basis: (get total-taxes-paid taxpayer-info)
            }
          )
          (ok calculated-amount)
        )
      computation-error (err computation-error)
    )
  )
)

;; Processes and distributes an approved rebate claim
(define-public (disburse-approved-rebate (taxpayer-wallet principal) (claim-fiscal-year uint))
  (begin
    (asserts! (or (verify-admin-privileges) (is-eq tx-sender taxpayer-wallet)) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (ensure-system-operational) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (validate-principal-address taxpayer-wallet) ERR-INVALID-ADDRESS)
    (asserts! (validate-fiscal-year claim-fiscal-year) ERR-YEAR-OUT-OF-RANGE)
    (match (map-get? taxpayer-rebate-claims { wallet-address: taxpayer-wallet, fiscal-year: claim-fiscal-year })
      claim-record
        (begin
          (asserts! (not (get distribution-completed claim-record)) ERR-REBATE-ALREADY-WITHDRAWN)
          (asserts! (<= stacks-block-height (get claim-expiration-block claim-record)) ERR-CLAIM-PERIOD-EXPIRED)
          (let ((disbursement-amount (get calculated-rebate-amount claim-record)))
            (asserts! (<= disbursement-amount (var-get available-rebate-pool)) ERR-POOL-FUNDS-DEPLETED)
            (map-set taxpayer-rebate-claims
              { wallet-address: taxpayer-wallet, fiscal-year: claim-fiscal-year }
              (merge claim-record { distribution-completed: true })
            )
            (var-set available-rebate-pool (- (var-get available-rebate-pool) disbursement-amount))
            (var-set cumulative-rebates-paid (+ (var-get cumulative-rebates-paid) disbursement-amount))
            (ok disbursement-amount)
          )
        )
      ERR-TAXPAYER-INELIGIBLE
    )
  )
)

;; Deposits funds into the rebate pool
(define-public (deposit-rebate-funds (deposit-amount uint))
  (begin
    (asserts! (verify-admin-privileges) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (> deposit-amount u0) ERR-AMOUNT-BELOW-MINIMUM)
    (var-set available-rebate-pool (+ (var-get available-rebate-pool) deposit-amount))
    (var-set total-contract-holdings (+ (var-get total-contract-holdings) deposit-amount))
    (ok deposit-amount)
  )
)

;; Withdraws funds from the contract balance
(define-public (extract-contract-funds (withdrawal-amount uint))
  (begin
    (asserts! (verify-contract-owner) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (> withdrawal-amount u0) ERR-AMOUNT-BELOW-MINIMUM)
    (asserts! (<= withdrawal-amount (var-get total-contract-holdings)) ERR-POOL-FUNDS-DEPLETED)
    (var-set total-contract-holdings (- (var-get total-contract-holdings) withdrawal-amount))
    (ok withdrawal-amount)
  )
)

;; Retrieves stored information for a specific taxpayer
(define-read-only (fetch-taxpayer-details (taxpayer-wallet principal))
  (map-get? registered-taxpayer-records { wallet-address: taxpayer-wallet })
)

;; Retrieves rebate claim details for a taxpayer and year
(define-read-only (fetch-claim-details (taxpayer-wallet principal) (claim-fiscal-year uint))
  (map-get? taxpayer-rebate-claims { wallet-address: taxpayer-wallet, fiscal-year: claim-fiscal-year })
)

;; Retrieves configuration for a specific income bracket
(define-read-only (fetch-bracket-configuration (bracket-id uint))
  (map-get? income-bracket-definitions { bracket-index: bracket-id })
)

;; Returns comprehensive contract statistics
(define-read-only (fetch-system-statistics)
  {
    contract-balance: (var-get total-contract-holdings),
    rebate-pool-balance: (var-get available-rebate-pool),
    total-rebates-distributed: (var-get cumulative-rebates-paid),
    current-tax-year: (var-get active-fiscal-year),
    emergency-pause: (var-get system-operations-paused)
  }
)

;; Estimates potential rebate amount for a taxpayer
(define-read-only (project-rebate-amount (taxpayer-wallet principal))
  (match (map-get? registered-taxpayer-records { wallet-address: taxpayer-wallet })
    taxpayer-data
      (match (compute-rebate-from-tax-and-rate
               (get total-taxes-paid taxpayer-data)
               (get applicable-rebate-rate taxpayer-data))
        estimated-amount (some estimated-amount)
        calculation-error none
      )
    none
  )
)

;; Verifies if taxpayer is eligible for rebate in specific year
(define-read-only (verify-claim-eligibility (taxpayer-wallet principal) (claim-fiscal-year uint))
  (let (
    (taxpayer-qualified (match (map-get? registered-taxpayer-records { wallet-address: taxpayer-wallet })
      taxpayer-data (get qualification-status taxpayer-data)
      false
    ))
    (claim-not-withdrawn (match (map-get? taxpayer-rebate-claims { wallet-address: taxpayer-wallet, fiscal-year: claim-fiscal-year })
      claim-data (not (get distribution-completed claim-data))
      true
    ))
  )
    (and taxpayer-qualified claim-not-withdrawn (validate-fiscal-year claim-fiscal-year))
  )
)

;; Updates the active fiscal year for processing
(define-public (update-active-fiscal-year (new-year uint))
  (begin
    (asserts! (verify-admin-privileges) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (validate-fiscal-year new-year) ERR-YEAR-OUT-OF-RANGE)
    (ok (var-set active-fiscal-year new-year))
  )
)

;; Processes rebates for multiple taxpayers in batch
(define-public (batch-process-rebate-calculations (taxpayer-list (list 50 principal)) (processing-year uint))
  (begin
    (asserts! (verify-admin-privileges) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (ensure-system-operational) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (validate-fiscal-year processing-year) ERR-YEAR-OUT-OF-RANGE)
    (ok (map process-individual-rebate taxpayer-list))
  )
)

;; Helper function for batch processing individual rebates
(define-private (process-individual-rebate (taxpayer-wallet principal))
  (calculate-taxpayer-rebate taxpayer-wallet (var-get active-fiscal-year))
)

;; Checks if a rebate claim has expired
(define-read-only (check-claim-expiration-status (taxpayer-wallet principal) (claim-fiscal-year uint))
  (match (map-get? taxpayer-rebate-claims { wallet-address: taxpayer-wallet, fiscal-year: claim-fiscal-year })
    claim-data (> stacks-block-height (get claim-expiration-block claim-data))
    false
  )
)

;; Calculates remaining blocks until claim expiration
(define-read-only (calculate-blocks-until-expiry (taxpayer-wallet principal) (claim-fiscal-year uint))
  (match (map-get? taxpayer-rebate-claims { wallet-address: taxpayer-wallet, fiscal-year: claim-fiscal-year })
    claim-data
      (if (> (get claim-expiration-block claim-data) stacks-block-height)
        (some (- (get claim-expiration-block claim-data) stacks-block-height))
        (some u0))
    none
  )
)

;; Initialize default income brackets with rebate rates
(map-set income-bracket-definitions { bracket-index: u1 } { income-floor: u0, income-ceiling: u50000, rebate-rate: u10, bracket-enabled: true })
(map-set income-bracket-definitions { bracket-index: u2 } { income-floor: u50001, income-ceiling: u100000, rebate-rate: u15, bracket-enabled: true })
(map-set income-bracket-definitions { bracket-index: u3 } { income-floor: u100001, income-ceiling: u250000, rebate-rate: u20, bracket-enabled: true })
(map-set income-bracket-definitions { bracket-index: u4 } { income-floor: u250001, income-ceiling: u500000, rebate-rate: u25, bracket-enabled: true })
(map-set income-bracket-definitions { bracket-index: u5 } { income-floor: u500001, income-ceiling: u100000000, rebate-rate: u30, bracket-enabled: true })