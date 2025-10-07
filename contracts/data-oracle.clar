;; title: data-oracle
;; version: 1.0.0
;; summary: Smart contract to fetch and store verified financial behavior data
;; description: This contract manages financial data from various sources,
;;              validates data integrity, and maintains data source reputation

;; Error constants
(define-constant ERR-UNAUTHORIZED (err u1001))
(define-constant ERR-DATA-SOURCE-NOT-FOUND (err u1002))
(define-constant ERR-INVALID-DATA (err u1003))
(define-constant ERR-INSUFFICIENT-REPUTATION (err u1004))
(define-constant ERR-DATA-ALREADY-EXISTS (err u1005))
(define-constant ERR-INVALID-TIMESTAMP (err u1006))
(define-constant ERR-DATA-TOO-OLD (err u1007))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MIN-REPUTATION u50)
(define-constant MAX-DATA-AGE u144) ;; blocks (~24 hours)
(define-constant DATA-VALIDATION-THRESHOLD u3)

;; Data variables
(define-data-var next-data-id uint u1)
(define-data-var next-source-id uint u1)
(define-data-var total-data-points uint u0)
(define-data-var contract-active bool true)

;; Data maps
;; Store data source information and reputation
(define-map data-sources
  { source-id: uint }
  {
    name: (string-ascii 50),
    reputation: uint,
    total-submissions: uint,
    successful-validations: uint,
    owner: principal,
    active: bool,
    created-at: uint
  }
)

;; Store financial data points
(define-map financial-data
  { data-id: uint }
  {
    user-address: principal,
    data-type: (string-ascii 30),
    data-value: uint,
    data-hash: (buff 32),
    source-id: uint,
    timestamp: uint,
    block-height: uint,
    validated: bool,
    validation-count: uint
  }
)

;; Track data validations
(define-map data-validations
  { data-id: uint, validator: principal }
  {
    validation-result: bool,
    timestamp: uint,
    reputation-impact: int
  }
)

;; User data aggregation
(define-map user-data-summary
  { user: principal }
  {
    total-data-points: uint,
    last-update: uint,
    defi-score: uint,
    trading-volume: uint,
    lending-history: uint,
    payment-reliability: uint
  }
)

;; Data source registration
(define-public (register-data-source (name (string-ascii 50)))
  (let
    (
      (source-id (var-get next-source-id))
    )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (> (len name) u0) ERR-INVALID-DATA)
    
    (map-set data-sources
      { source-id: source-id }
      {
        name: name,
        reputation: u100, ;; Starting reputation
        total-submissions: u0,
        successful-validations: u0,
        owner: tx-sender,
        active: true,
        created-at: stacks-block-height
      }
    )
    
    (var-set next-source-id (+ source-id u1))
    (ok source-id)
  )
)

;; Submit financial data
(define-public (submit-financial-data
    (user-address principal)
    (data-type (string-ascii 30))
    (data-value uint)
    (data-hash (buff 32))
    (source-id uint)
  )
  (let
    (
      (data-id (var-get next-data-id))
      (source-info (unwrap! (map-get? data-sources { source-id: source-id }) ERR-DATA-SOURCE-NOT-FOUND))
    )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (get active source-info) ERR-DATA-SOURCE-NOT-FOUND)
    (asserts! (>= (get reputation source-info) MIN-REPUTATION) ERR-INSUFFICIENT-REPUTATION)
    (asserts! (> (len data-type) u0) ERR-INVALID-DATA)
    (asserts! (> data-value u0) ERR-INVALID-DATA)
    
    ;; Store the financial data
    (map-set financial-data
      { data-id: data-id }
      {
        user-address: user-address,
        data-type: data-type,
        data-value: data-value,
        data-hash: data-hash,
        source-id: source-id,
        timestamp: (unwrap-panic (get-stacks-block-info? time stacks-block-height)),
        block-height: stacks-block-height,
        validated: false,
        validation-count: u0
      }
    )
    
    ;; Update counters
    (var-set next-data-id (+ data-id u1))
    (var-set total-data-points (+ (var-get total-data-points) u1))
    
    ;; Update source statistics
    (map-set data-sources
      { source-id: source-id }
      (merge source-info { total-submissions: (+ (get total-submissions source-info) u1) })
    )
    
    (ok data-id)
  )
)

;; Validate submitted data
(define-public (validate-data (data-id uint) (validation-result bool))
  (let
    (
      (data-info (unwrap! (map-get? financial-data { data-id: data-id }) ERR-DATA-SOURCE-NOT-FOUND))
      (source-info (unwrap! (map-get? data-sources { source-id: (get source-id data-info) }) ERR-DATA-SOURCE-NOT-FOUND))
      (current-validations (get validation-count data-info))
    )
    (asserts! (var-get contract-active) ERR-UNAUTHORIZED)
    (asserts! (not (get validated data-info)) ERR-DATA-ALREADY-EXISTS)
    (asserts! (<= (- stacks-block-height (get block-height data-info)) MAX-DATA-AGE) ERR-DATA-TOO-OLD)
    
    ;; Record validation
    (map-set data-validations
      { data-id: data-id, validator: tx-sender }
      {
        validation-result: validation-result,
        timestamp: (unwrap-panic (get-stacks-block-info? time stacks-block-height)),
        reputation-impact: (if validation-result 5 -3)
      }
    )
    
    ;; Update data validation count
    (let
      (
        (new-validation-count (+ current-validations u1))
        (is-validated (>= new-validation-count DATA-VALIDATION-THRESHOLD))
      )
      (map-set financial-data
        { data-id: data-id }
        (merge data-info 
          { 
            validation-count: new-validation-count,
            validated: is-validated
          }
        )
      )
      
      ;; Update source reputation if validated
      (if is-validated
        (begin
          (if validation-result
            (map-set data-sources
              { source-id: (get source-id data-info) }
              (merge source-info 
                { 
                  reputation: (+ (get reputation source-info) u10),
                  successful-validations: (+ (get successful-validations source-info) u1)
                }
              )
            )
            (map-set data-sources
              { source-id: (get source-id data-info) }
              (merge source-info 
                { 
                  reputation: (if (> (get reputation source-info) u10) 
                               (- (get reputation source-info) u10) 
                               u0)
                }
              )
            )
          )
          (try! (update-user-summary (get user-address data-info) data-id))
        )
        false
      )
    )
    
    (ok validation-result)
  )
)

;; Update user data summary
(define-private (update-user-summary (user principal) (data-id uint))
  (let
    (
      (data-info (unwrap! (map-get? financial-data { data-id: data-id }) ERR-DATA-SOURCE-NOT-FOUND))
      (current-summary (default-to 
        {
          total-data-points: u0,
          last-update: u0,
          defi-score: u0,
          trading-volume: u0,
          lending-history: u0,
          payment-reliability: u0
        }
        (map-get? user-data-summary { user: user })
      ))
      (data-type (get data-type data-info))
      (data-value (get data-value data-info))
    )
    
    (let
      (
        (updated-summary
          (merge current-summary
            {
              total-data-points: (+ (get total-data-points current-summary) u1),
              last-update: stacks-block-height,
              defi-score: (if (is-eq data-type "defi-activity") 
                           (+ (get defi-score current-summary) data-value)
                           (get defi-score current-summary)),
              trading-volume: (if (is-eq data-type "trading-volume") 
                               (+ (get trading-volume current-summary) data-value)
                               (get trading-volume current-summary)),
              lending-history: (if (is-eq data-type "lending-activity") 
                                (+ (get lending-history current-summary) data-value)
                                (get lending-history current-summary)),
              payment-reliability: (if (is-eq data-type "payment-record") 
                                     data-value
                                     (get payment-reliability current-summary))
            }
          )
        )
      )
      (map-set user-data-summary { user: user } updated-summary)
      (ok true)
    )
  )
)

;; Administrative functions
(define-public (deactivate-source (source-id uint))
  (let
    (
      (source-info (unwrap! (map-get? data-sources { source-id: source-id }) ERR-DATA-SOURCE-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    
    (map-set data-sources
      { source-id: source-id }
      (merge source-info { active: false })
    )
    (ok true)
  )
)

(define-public (toggle-contract (active bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set contract-active active)
    (ok active)
  )
)

;; Read-only functions
(define-read-only (get-data-source (source-id uint))
  (map-get? data-sources { source-id: source-id })
)

(define-read-only (get-financial-data (data-id uint))
  (map-get? financial-data { data-id: data-id })
)

(define-read-only (get-user-summary (user principal))
  (map-get? user-data-summary { user: user })
)

(define-read-only (get-data-validation (data-id uint) (validator principal))
  (map-get? data-validations { data-id: data-id, validator: validator })
)

(define-read-only (get-contract-stats)
  {
    total-data-points: (var-get total-data-points),
    next-data-id: (var-get next-data-id),
    next-source-id: (var-get next-source-id),
    contract-active: (var-get contract-active)
  }
)

