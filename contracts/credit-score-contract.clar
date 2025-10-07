;; title: credit-score-contract
;; version: 1.0.0
;; summary: Smart contract to calculate and update blockchain-based credit scores
;; description: This contract processes financial data to generate AI-driven credit scores,
;;              maintains score history, and provides risk assessment capabilities

;; Error constants
(define-constant ERR-UNAUTHORIZED (err u2001))
(define-constant ERR-USER-NOT-FOUND (err u2002))
(define-constant ERR-INVALID-SCORE (err u2003))
(define-constant ERR-INSUFFICIENT-DATA (err u2004))
(define-constant ERR-SCORE-NOT-READY (err u2005))
(define-constant ERR-INVALID-PARAMETERS (err u2006))
(define-constant ERR-CONTRACT-PAUSED (err u2007))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MIN-SCORE u300)
(define-constant MAX-SCORE u850)
(define-constant DEFAULT-SCORE u600)
(define-constant MIN-DATA-POINTS u5)
(define-constant SCORE-UPDATE-INTERVAL u72) ;; blocks (~12 hours)
(define-constant RISK-THRESHOLD-LOW u650)
(define-constant RISK-THRESHOLD-MEDIUM u500)

;; Scoring weights (out of 100)
(define-constant WEIGHT-DEFI-ACTIVITY u30)
(define-constant WEIGHT-TRADING-VOLUME u25)
(define-constant WEIGHT-LENDING-HISTORY u35)
(define-constant WEIGHT-PAYMENT-RELIABILITY u10)

;; Data variables
(define-data-var total-users uint u0)
(define-data-var total-score-calculations uint u0)
(define-data-var contract-paused bool false)
(define-data-var score-version uint u1)

;; Data maps
;; Store user credit scores and metadata
(define-map user-credit-scores
  { user: principal }
  {
    current-score: uint,
    previous-score: uint,
    score-trend: int,
    last-updated: uint,
    calculation-count: uint,
    risk-level: (string-ascii 10),
    confidence-level: uint,
    data-points-used: uint
  }
)

;; Score history tracking
(define-map score-history
  { user: principal, timestamp: uint }
  {
    score: uint,
    risk-factors: (list 5 (string-ascii 30)),
    positive-factors: (list 5 (string-ascii 30)),
    calculation-method: (string-ascii 20),
    confidence: uint
  }
)

;; User risk assessment
(define-map risk-assessments
  { user: principal }
  {
    default-probability: uint,
    volatility-score: uint,
    stability-rating: uint,
    fraud-risk: uint,
    market-exposure: uint,
    last-assessment: uint
  }
)

;; Credit score factors breakdown
(define-map score-factors
  { user: principal }
  {
    defi-factor: uint,
    trading-factor: uint,
    lending-factor: uint,
    payment-factor: uint,
    defi-weight: uint,
    trading-weight: uint,
    lending-weight: uint,
    payment-weight: uint
  }
)

;; Calculate credit score based on financial data
(define-public (calculate-credit-score 
    (user principal)
    (defi-score uint)
    (trading-volume uint)
    (lending-history uint)
    (payment-reliability uint)
    (total-data-points uint)
  )
  (let
    (
      (current-score-info (map-get? user-credit-scores { user: user }))
      (last-update (match current-score-info some-score (get last-updated some-score) u0))
    )
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
    (asserts! (>= total-data-points MIN-DATA-POINTS) ERR-INSUFFICIENT-DATA)
    (asserts! (> (- stacks-block-height last-update) SCORE-UPDATE-INTERVAL) ERR-SCORE-NOT-READY)
    
    (let
      (
        (normalized-defi (normalize-factor defi-score u1000))
        (normalized-trading (normalize-factor trading-volume u10000))
        (normalized-lending (normalize-factor lending-history u1000))
        (normalized-payment (normalize-factor payment-reliability u100))
        
        (weighted-defi (* normalized-defi WEIGHT-DEFI-ACTIVITY))
        (weighted-trading (* normalized-trading WEIGHT-TRADING-VOLUME))
        (weighted-lending (* normalized-lending WEIGHT-LENDING-HISTORY))
        (weighted-payment (* normalized-payment WEIGHT-PAYMENT-RELIABILITY))
        
        (raw-score (/ (+ weighted-defi weighted-trading weighted-lending weighted-payment) u100))
        (adjusted-score (adjust-score-range raw-score))
        (confidence (calculate-confidence total-data-points))
        (risk-level (determine-risk-level adjusted-score))
        
        (previous-score (match current-score-info 
                          some-score (get current-score some-score) 
                          DEFAULT-SCORE))
        (score-trend (- (to-int adjusted-score) (to-int previous-score)))
      )
      
      ;; Store score factors
      (map-set score-factors
        { user: user }
        {
          defi-factor: normalized-defi,
          trading-factor: normalized-trading,
          lending-factor: normalized-lending,
          payment-factor: normalized-payment,
          defi-weight: WEIGHT-DEFI-ACTIVITY,
          trading-weight: WEIGHT-TRADING-VOLUME,
          lending-weight: WEIGHT-LENDING-HISTORY,
          payment-weight: WEIGHT-PAYMENT-RELIABILITY
        }
      )
      
      ;; Update user credit score
      (map-set user-credit-scores
        { user: user }
        {
          current-score: adjusted-score,
          previous-score: previous-score,
          score-trend: score-trend,
          last-updated: stacks-block-height,
          calculation-count: (+ (match current-score-info 
                                  some-score (get calculation-count some-score) 
                                  u0) u1),
          risk-level: risk-level,
          confidence-level: confidence,
          data-points-used: total-data-points
        }
      )
      
      ;; Store score history
      (map-set score-history
        { user: user, timestamp: stacks-block-height }
        {
          score: adjusted-score,
          risk-factors: (identify-risk-factors normalized-defi normalized-trading normalized-lending normalized-payment),
          positive-factors: (identify-positive-factors normalized-defi normalized-trading normalized-lending normalized-payment),
          calculation-method: "AI-weighted-sum",
          confidence: confidence
        }
      )
      
      ;; Update counters
      (if (is-none current-score-info)
        (var-set total-users (+ (var-get total-users) u1))
        true
      )
      (var-set total-score-calculations (+ (var-get total-score-calculations) u1))
      
      ;; Calculate risk assessment
      (unwrap! (update-risk-assessment user adjusted-score confidence total-data-points) ERR-INVALID-PARAMETERS)
      
      (ok adjusted-score)
    )
  )
)

;; Update risk assessment for a user
(define-private (update-risk-assessment (user principal) (score uint) (confidence uint) (data-points uint))
  (let
    (
      (default-prob (calculate-default-probability score confidence))
      (volatility (calculate-volatility-score score data-points))
      (stability (calculate-stability-rating score confidence))
      (fraud-risk (calculate-fraud-risk data-points confidence))
      (market-exposure (calculate-market-exposure score))
    )
    (map-set risk-assessments
      { user: user }
      {
        default-probability: default-prob,
        volatility-score: volatility,
        stability-rating: stability,
        fraud-risk: fraud-risk,
        market-exposure: market-exposure,
        last-assessment: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Helper function to normalize factors
(define-private (normalize-factor (value uint) (max-value uint))
  (if (> value max-value)
    u100
    (/ (* value u100) max-value)
  )
)

;; Adjust score to fit within valid range
(define-private (adjust-score-range (raw-score uint))
  (if (< raw-score MIN-SCORE)
    MIN-SCORE
    (if (> raw-score MAX-SCORE)
      MAX-SCORE
      raw-score
    )
  )
)

;; Calculate confidence based on data points
(define-private (calculate-confidence (data-points uint))
  (if (>= data-points u50)
    u95
    (if (>= data-points u20)
      u85
      (if (>= data-points u10)
        u70
        u50
      )
    )
  )
)

;; Determine risk level based on score
(define-private (determine-risk-level (score uint))
  (if (>= score RISK-THRESHOLD-LOW)
    "low"
    (if (>= score RISK-THRESHOLD-MEDIUM)
      "medium"
      "high"
    )
  )
)

;; Calculate default probability (inverse relationship with score)
(define-private (calculate-default-probability (score uint) (confidence uint))
  (let
    (
      (base-probability (- u100 (/ (* score u100) MAX-SCORE)))
      (confidence-adjusted (/ (* base-probability (- u100 confidence)) u100))
    )
    (if (< confidence-adjusted u5) u5 confidence-adjusted)
  )
)

;; Calculate volatility score
(define-private (calculate-volatility-score (score uint) (data-points uint))
  (let
    (
      (stability-factor (if (>= data-points u20) u80 u50))
      (score-factor (/ score u10))
    )
    (if (> (+ stability-factor score-factor) u100) u100 (+ stability-factor score-factor))
  )
)

;; Calculate stability rating
(define-private (calculate-stability-rating (score uint) (confidence uint))
  (/ (+ score confidence) u2)
)

;; Calculate fraud risk (lower is better)
(define-private (calculate-fraud-risk (data-points uint) (confidence uint))
  (let
    (
      (data-risk (if (>= data-points u30) u10 u30))
      (confidence-risk (- u100 confidence))
    )
    (/ (+ data-risk confidence-risk) u2)
  )
)

;; Calculate market exposure
(define-private (calculate-market-exposure (score uint))
  (if (>= score u700)
    u60  ;; Lower exposure for high scores
    u80  ;; Higher exposure for low scores
  )
)

;; Identify risk factors
(define-private (identify-risk-factors (defi uint) (trading uint) (lending uint) (payment uint))
  (let
    (
      (risk-factors-list (list))
    )
    (if (< defi u30)
      (list "low-defi-activity" "" "" "" "")
      (if (< trading u20)
        (list "low-trading-volume" "" "" "" "")
        (if (< lending u25)
          (list "poor-lending-history" "" "" "" "")
          (if (< payment u40)
            (list "unreliable-payments" "" "" "" "")
            (list "" "" "" "" "")
          )
        )
      )
    )
  )
)

;; Identify positive factors  
(define-private (identify-positive-factors (defi uint) (trading uint) (lending uint) (payment uint))
  (if (>= payment u80)
    (list "excellent-payments" "" "" "" "")
    (if (>= lending u70)
      (list "strong-lending-history" "" "" "" "")
      (if (>= defi u60)
        (list "high-defi-engagement" "" "" "" "")
        (if (>= trading u50)
          (list "active-trader" "" "" "" "")
          (list "" "" "" "" "")
        )
      )
    )
  )
)

;; Administrative functions
(define-public (pause-contract)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set contract-paused true)
    (ok true)
  )
)

(define-public (resume-contract)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set contract-paused false)
    (ok true)
  )
)

(define-public (update-score-version)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set score-version (+ (var-get score-version) u1))
    (ok (var-get score-version))
  )
)

;; Read-only functions
(define-read-only (get-credit-score (user principal))
  (map-get? user-credit-scores { user: user })
)

(define-read-only (get-score-history (user principal) (timestamp uint))
  (map-get? score-history { user: user, timestamp: timestamp })
)

(define-read-only (get-risk-assessment (user principal))
  (map-get? risk-assessments { user: user })
)

(define-read-only (get-score-factors (user principal))
  (map-get? score-factors { user: user })
)

(define-read-only (get-user-risk-level (user principal))
  (match (map-get? user-credit-scores { user: user })
    some-score (ok (get risk-level some-score))
    ERR-USER-NOT-FOUND
  )
)

(define-read-only (get-default-probability (user principal))
  (match (map-get? risk-assessments { user: user })
    some-assessment (ok (get default-probability some-assessment))
    ERR-USER-NOT-FOUND
  )
)

(define-read-only (is-score-ready (user principal))
  (match (map-get? user-credit-scores { user: user })
    some-score (ok (> (- stacks-block-height (get last-updated some-score)) SCORE-UPDATE-INTERVAL))
    (ok true) ;; First calculation is always ready
  )
)

(define-read-only (get-contract-stats)
  {
    total-users: (var-get total-users),
    total-calculations: (var-get total-score-calculations),
    contract-paused: (var-get contract-paused),
    score-version: (var-get score-version),
    min-score: MIN-SCORE,
    max-score: MAX-SCORE,
    default-score: DEFAULT-SCORE
  }
)

