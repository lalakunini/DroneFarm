;; DroneFarm - Drone Registry Contract
;; Manages agricultural drone registration, tokenization, and ownership

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-registered (err u103))
(define-constant err-invalid-drone (err u104))
(define-constant err-insufficient-funds (err u105))
(define-constant err-drone-unavailable (err u106))
(define-constant err-invalid-status (err u107))
(define-constant err-maintenance-required (err u108))
(define-constant err-invalid-token-amount (err u109))
(define-constant err-transfer-failed (err u110))

;; Drone statuses
(define-constant status-available "available")
(define-constant status-leased "leased")
(define-constant status-maintenance "maintenance")
(define-constant status-retired "retired")
(define-constant status-pending "pending")

;; Certification levels
(define-constant cert-basic "basic")
(define-constant cert-premium "premium")
(define-constant cert-enterprise "enterprise")

;; Configuration constants
(define-constant registration-fee u50000) ;; 0.05 STX
(define-constant min-insurance-coverage u100000) ;; 0.1 STX minimum
(define-constant max-flight-hours u10000) ;; Maximum flight hours before maintenance
(define-constant token-multiplier u1000) ;; 1 STX = 1000 tokens

;; Data Variables
(define-data-var next-drone-id uint u1)
(define-data-var total-drones uint u0)
(define-data-var total-value-locked uint u0)
(define-data-var total-tokens-issued uint u0)
(define-data-var platform-fee-rate uint u500) ;; 5% in basis points

;; Data Maps
(define-map drones
  { drone-id: uint }
  {
    owner: principal,
    model: (string-ascii 50),
    manufacturer: (string-ascii 50),
    serial-number: (string-ascii 30),
    capabilities: (list 10 (string-ascii 20)),
    max-payload: uint,
    flight-time: uint,
    range: uint,
    registration-date: uint,
    certification-level: (string-ascii 20),
    insurance-coverage: uint,
    location: (string-ascii 100),
    status: (string-ascii 20),
    total-flight-hours: uint,
    last-maintenance: uint,
    maintenance-due: uint,
    token-supply: uint,
    current-value: uint,
    is-active: bool,
    performance-rating: uint
  }
)

(define-map drone-tokens
  { drone-id: uint, holder: principal }
  {
    token-balance: uint,
    purchase-price: uint,
    purchase-date: uint,
    total-earnings: uint,
    last-dividend: uint
  }
)

(define-map drone-operators
  { drone-id: uint, operator: principal }
  {
    certification-level: (string-ascii 20),
    approved-date: uint,
    total-operations: uint,
    rating: uint,
    is-active: bool
  }
)

(define-map maintenance-records
  { drone-id: uint, record-id: uint }
  {
    maintenance-type: (string-ascii 50),
    performed-by: principal,
    date: uint,
    cost: uint,
    description: (string-ascii 200),
    next-due: uint
  }
)

(define-map drone-metrics
  { drone-id: uint }
  {
    total-leases: uint,
    total-revenue: uint,
    average-rating: uint,
    utilization-rate: uint,
    maintenance-cost: uint,
    profit-margin: uint
  }
)

(define-map serial-registry
  { serial-number: (string-ascii 30) }
  {
    drone-id: uint,
    registration-date: uint
  }
)

;; Read-only functions
(define-read-only (get-drone (drone-id uint))
  (map-get? drones { drone-id: drone-id })
)

(define-read-only (get-drone-tokens (drone-id uint) (holder principal))
  (map-get? drone-tokens { drone-id: drone-id, holder: holder })
)

(define-read-only (get-drone-by-serial (serial-number (string-ascii 30)))
  (let ((registry-entry (map-get? serial-registry { serial-number: serial-number })))
    (match registry-entry
      entry (get-drone (get drone-id entry))
      none
    )
  )
)

(define-read-only (is-drone-available (drone-id uint))
  (match (get-drone drone-id)
    drone-data (and
                 (is-eq (get status drone-data) status-available)
                 (get is-active drone-data)
                 (< (get total-flight-hours drone-data) (get maintenance-due drone-data))
               )
    false
  )
)

(define-read-only (get-drone-operator (drone-id uint) (operator principal))
  (map-get? drone-operators { drone-id: drone-id, operator: operator })
)

(define-read-only (get-maintenance-record (drone-id uint) (record-id uint))
  (map-get? maintenance-records { drone-id: drone-id, record-id: record-id })
)

(define-read-only (get-drone-metrics (drone-id uint))
  (map-get? drone-metrics { drone-id: drone-id })
)

(define-read-only (calculate-token-value (drone-id uint))
  (match (get-drone drone-id)
    drone-data
      (let ((base-value (get current-value drone-data))
            (token-supply (get token-supply drone-data)))
        (if (> token-supply u0)
          (ok (/ base-value token-supply))
          (ok u0)
        )
      )
    (err err-not-found)
  )
)

(define-read-only (get-platform-stats)
  {
    total-drones: (var-get total-drones),
    total-value-locked: (var-get total-value-locked),
    total-tokens-issued: (var-get total-tokens-issued),
    platform-fee-rate: (var-get platform-fee-rate)
  }
)

;; Private functions
(define-private (is-valid-certification (cert-level (string-ascii 20)))
  (or
    (is-eq cert-level cert-basic)
    (or
      (is-eq cert-level cert-premium)
      (is-eq cert-level cert-enterprise)
    )
  )
)

(define-private (is-valid-status (status (string-ascii 20)))
  (or
    (is-eq status status-available)
    (or
      (is-eq status status-leased)
      (or
        (is-eq status status-maintenance)
        (or
          (is-eq status status-retired)
          (is-eq status status-pending)
        )
      )
    )
  )
)

(define-private (validate-drone-specs (model (string-ascii 50)) (manufacturer (string-ascii 50)) (serial-number (string-ascii 30)) (capabilities (list 10 (string-ascii 20))))
  (and
    (> (len model) u0)
    (> (len manufacturer) u0)
    (> (len serial-number) u5)
    (> (len capabilities) u0)
    (<= (len capabilities) u10)
  )
)

(define-private (calculate-maintenance-due (flight-time uint) (total-hours uint))
  (let ((hours-since-maintenance (- total-hours u0))
        (maintenance-interval (if (> flight-time u100) u500 u1000)))
    (+ total-hours maintenance-interval)
  )
)

(define-private (update-drone-metrics (drone-id uint) (revenue-delta uint))
  (let ((current-metrics (default-to
                         { total-leases: u0, total-revenue: u0, average-rating: u0, utilization-rate: u0, maintenance-cost: u0, profit-margin: u0 }
                         (get-drone-metrics drone-id))))
    (map-set drone-metrics
      { drone-id: drone-id }
      {
        total-leases: (+ (get total-leases current-metrics) u1),
        total-revenue: (+ (get total-revenue current-metrics) revenue-delta),
        average-rating: (get average-rating current-metrics),
        utilization-rate: (get utilization-rate current-metrics),
        maintenance-cost: (get maintenance-cost current-metrics),
        profit-margin: (get profit-margin current-metrics)
      }
    )
    (ok true)
  )
)

;; Public functions
(define-public (register-drone
  (model (string-ascii 50))
  (manufacturer (string-ascii 50))
  (serial-number (string-ascii 30))
  (capabilities (list 10 (string-ascii 20)))
  (max-payload uint)
  (flight-time uint)
  (range uint)
  (certification-level (string-ascii 20))
  (insurance-coverage uint)
  (location (string-ascii 100))
  )
  (let ((drone-id (var-get next-drone-id))
        (registrant tx-sender))
    ;; Validate inputs
    (asserts! (validate-drone-specs model manufacturer serial-number capabilities) err-invalid-drone)
    (asserts! (is-valid-certification certification-level) err-invalid-drone)
    (asserts! (>= insurance-coverage min-insurance-coverage) err-invalid-drone)
    (asserts! (>= (stx-get-balance registrant) registration-fee) err-insufficient-funds)
    (asserts! (is-none (map-get? serial-registry { serial-number: serial-number })) err-already-registered)
    
    ;; Transfer registration fee
    (try! (stx-transfer? registration-fee registrant (as-contract tx-sender)))
    
    ;; Create drone record
    (map-set drones
      { drone-id: drone-id }
      {
        owner: registrant,
        model: model,
        manufacturer: manufacturer,
        serial-number: serial-number,
        capabilities: capabilities,
        max-payload: max-payload,
        flight-time: flight-time,
        range: range,
        registration-date: stacks-block-height,
        certification-level: certification-level,
        insurance-coverage: insurance-coverage,
        location: location,
        status: status-pending,
        total-flight-hours: u0,
        last-maintenance: stacks-block-height,
        maintenance-due: (calculate-maintenance-due flight-time u0),
        token-supply: u0,
        current-value: u0,
        is-active: false,
        performance-rating: u100
      }
    )
    
    ;; Register serial number
    (map-set serial-registry
      { serial-number: serial-number }
      {
        drone-id: drone-id,
        registration-date: stacks-block-height
      }
    )
    
    ;; Initialize metrics
    (map-set drone-metrics
      { drone-id: drone-id }
      {
        total-leases: u0,
        total-revenue: u0,
        average-rating: u0,
        utilization-rate: u0,
        maintenance-cost: u0,
        profit-margin: u0
      }
    )
    
    ;; Update counters
    (var-set next-drone-id (+ drone-id u1))
    (var-set total-drones (+ (var-get total-drones) u1))
    
    (ok drone-id)
  )
)

(define-public (tokenize-drone (drone-id uint) (valuation uint) (token-supply uint))
  (let ((drone-data (unwrap! (get-drone drone-id) err-not-found))
        (owner tx-sender))
    (asserts! (is-eq owner (get owner drone-data)) err-unauthorized)
    (asserts! (is-eq (get status drone-data) status-pending) err-invalid-status)
    (asserts! (> valuation u0) err-invalid-drone)
    (asserts! (> token-supply u0) err-invalid-token-amount)
    (asserts! (<= token-supply (* valuation token-multiplier)) err-invalid-token-amount)
    
    ;; Update drone with tokenization info
    (map-set drones
      { drone-id: drone-id }
      (merge drone-data
        {
          token-supply: token-supply,
          current-value: valuation,
          status: status-available,
          is-active: true
        }
      )
    )
    
    ;; Give initial tokens to owner
    (map-set drone-tokens
      { drone-id: drone-id, holder: owner }
      {
        token-balance: token-supply,
        purchase-price: valuation,
        purchase-date: stacks-block-height,
        total-earnings: u0,
        last-dividend: stacks-block-height
      }
    )
    
    ;; Update platform stats
    (var-set total-value-locked (+ (var-get total-value-locked) valuation))
    (var-set total-tokens-issued (+ (var-get total-tokens-issued) token-supply))
    
    (ok token-supply)
  )
)

(define-public (transfer-tokens (drone-id uint) (recipient principal) (amount uint))
  (let ((drone-data (unwrap! (get-drone drone-id) err-not-found))
        (sender-tokens (unwrap! (get-drone-tokens drone-id tx-sender) err-not-found))
        (recipient-tokens (default-to 
                          { token-balance: u0, purchase-price: u0, purchase-date: u0, total-earnings: u0, last-dividend: u0 }
                          (get-drone-tokens drone-id recipient))))
    (asserts! (>= (get token-balance sender-tokens) amount) err-insufficient-funds)
    (asserts! (> amount u0) err-invalid-token-amount)
    
    ;; Update sender balance
    (map-set drone-tokens
      { drone-id: drone-id, holder: tx-sender }
      (merge sender-tokens { token-balance: (- (get token-balance sender-tokens) amount) })
    )
    
    ;; Update recipient balance
    (map-set drone-tokens
      { drone-id: drone-id, holder: recipient }
      {
        token-balance: (+ (get token-balance recipient-tokens) amount),
        purchase-price: (get purchase-price recipient-tokens),
        purchase-date: (if (is-eq (get token-balance recipient-tokens) u0) stacks-block-height (get purchase-date recipient-tokens)),
        total-earnings: (get total-earnings recipient-tokens),
        last-dividend: (get last-dividend recipient-tokens)
      }
    )
    
    (ok true)
  )
)

(define-public (update-drone-status (drone-id uint) (new-status (string-ascii 20)))
  (let ((drone-data (unwrap! (get-drone drone-id) err-not-found))
        (caller tx-sender))
    (asserts! (or (is-eq caller (get owner drone-data)) (is-eq caller contract-owner)) err-unauthorized)
    (asserts! (is-valid-status new-status) err-invalid-status)
    
    (map-set drones
      { drone-id: drone-id }
      (merge drone-data { status: new-status })
    )
    
    (ok true)
  )
)

(define-public (add-operator (drone-id uint) (operator principal) (certification (string-ascii 20)))
  (let ((drone-data (unwrap! (get-drone drone-id) err-not-found))
        (caller tx-sender))
    (asserts! (is-eq caller (get owner drone-data)) err-unauthorized)
    (asserts! (is-valid-certification certification) err-invalid-drone)
    
    (map-set drone-operators
      { drone-id: drone-id, operator: operator }
      {
        certification-level: certification,
        approved-date: stacks-block-height,
        total-operations: u0,
        rating: u100,
        is-active: true
      }
    )
    
    (ok true)
  )
)

(define-public (record-maintenance (drone-id uint) (maintenance-type (string-ascii 50)) (cost uint) (description (string-ascii 200)))
  (let ((drone-data (unwrap! (get-drone drone-id) err-not-found))
        (caller tx-sender))
    (asserts! (or (is-eq caller (get owner drone-data)) (is-eq caller contract-owner)) err-unauthorized)
    
    (let ((record-id (+ (get total-flight-hours drone-data) u1))
          (next-due (+ stacks-block-height u1000))) ;; Maintenance due in ~7 days
      
      ;; Create maintenance record
      (map-set maintenance-records
        { drone-id: drone-id, record-id: record-id }
        {
          maintenance-type: maintenance-type,
          performed-by: caller,
          date: stacks-block-height,
          cost: cost,
          description: description,
          next-due: next-due
        }
      )
      
      ;; Update drone maintenance info
      (map-set drones
        { drone-id: drone-id }
        (merge drone-data
          {
            last-maintenance: stacks-block-height,
            maintenance-due: next-due,
            status: (if (is-eq (get status drone-data) status-maintenance) status-available (get status drone-data))
          }
        )
      )
      
      ;; Update metrics
      (let ((current-metrics (default-to
                             { total-leases: u0, total-revenue: u0, average-rating: u0, utilization-rate: u0, maintenance-cost: u0, profit-margin: u0 }
                             (get-drone-metrics drone-id))))
        (map-set drone-metrics
          { drone-id: drone-id }
          (merge current-metrics { maintenance-cost: (+ (get maintenance-cost current-metrics) cost) })
        )
      )
      
      (ok record-id)
    )
  )
)

(define-public (distribute-earnings (drone-id uint) (total-earnings uint))
  (let ((drone-data (unwrap! (get-drone drone-id) err-not-found))
        (caller tx-sender))
    (asserts! (is-eq caller contract-owner) err-owner-only)
    (asserts! (> total-earnings u0) err-invalid-token-amount)
    
    ;; Update drone metrics
    (let ((metrics-result (update-drone-metrics drone-id total-earnings))) true)
    
    (ok true)
  )
)

(define-public (update-flight-hours (drone-id uint) (additional-hours uint))
  (let ((drone-data (unwrap! (get-drone drone-id) err-not-found))
        (caller tx-sender))
    (asserts! (or (is-eq caller (get owner drone-data)) (is-eq caller contract-owner)) err-unauthorized)
    
    (let ((new-total-hours (+ (get total-flight-hours drone-data) additional-hours))
          (needs-maintenance (>= new-total-hours (get maintenance-due drone-data))))
      
      (map-set drones
        { drone-id: drone-id }
        (merge drone-data
          {
            total-flight-hours: new-total-hours,
            status: (if needs-maintenance status-maintenance (get status drone-data))
          }
        )
      )
      
      (ok new-total-hours)
    )
  )
)

;; Owner-only functions
(define-public (update-platform-fee (new-fee-rate uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-fee-rate u1000) err-invalid-drone) ;; Max 10%
    
    (var-set platform-fee-rate new-fee-rate)
    (ok new-fee-rate)
  )
)

(define-public (emergency-pause-drone (drone-id uint))
  (let ((drone-data (unwrap! (get-drone drone-id) err-not-found)))
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set drones
      { drone-id: drone-id }
      (merge drone-data { is-active: false, status: status-maintenance })
    )
    
    (ok true)
  )
)

;; title: drone-registry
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

