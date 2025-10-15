;; DroneFarm - Lease Marketplace Contract
;; Manages drone leasing, payments, and marketplace operations

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-lease (err u203))
(define-constant err-lease-not-active (err u204))
(define-constant err-insufficient-funds (err u205))
(define-constant err-drone-unavailable (err u206))
(define-constant err-lease-expired (err u207))
(define-constant err-already-rated (err u208))
(define-constant err-invalid-rating (err u209))
(define-constant err-payment-failed (err u210))
(define-constant err-lease-active (err u211))
(define-constant err-invalid-duration (err u212))

;; Lease statuses
(define-constant status-offered "offered")
(define-constant status-booked "booked")
(define-constant status-active "active")
(define-constant status-completed "completed")
(define-constant status-cancelled "cancelled")
(define-constant status-disputed "disputed")

;; Service types
(define-constant service-monitoring "monitoring")
(define-constant service-spraying "spraying")
(define-constant service-mapping "mapping")
(define-constant service-transport "transport")

;; Configuration constants
(define-constant marketplace-fee-rate u300) ;; 3% in basis points
(define-constant min-lease-duration u60) ;; 1 hour in minutes
(define-constant max-lease-duration u43200) ;; 30 days in minutes
(define-constant security-deposit-rate u2000) ;; 20% of lease cost
(define-constant dispute-resolution-time u1008) ;; 7 days in blocks

;; Data Variables
(define-data-var next-lease-id uint u1)
(define-data-var next-offer-id uint u1)
(define-data-var total-leases uint u0)
(define-data-var total-offers uint u0)
(define-data-var total-volume uint u0)
(define-data-var marketplace-treasury uint u0)

;; Data Maps
(define-map lease-offers
  { offer-id: uint }
  {
    drone-id: uint,
    lessor: principal,
    hourly-rate: uint,
    min-duration: uint,
    max-duration: uint,
    service-types: (list 5 (string-ascii 20)),
    location: (string-ascii 100),
    availability-start: uint,
    availability-end: uint,
    requirements: (string-ascii 200),
    created-at: uint,
    is-active: bool,
    total-bookings: uint
  }
)

(define-map lease-agreements
  { lease-id: uint }
  {
    offer-id: uint,
    drone-id: uint,
    lessor: principal,
    lessee: principal,
    start-time: uint,
    end-time: uint,
    duration-minutes: uint,
    hourly-rate: uint,
    total-cost: uint,
    security-deposit: uint,
    service-type: (string-ascii 30),
    location: (string-ascii 100),
    status: (string-ascii 20),
    created-at: uint,
    started-at: uint,
    completed-at: uint,
    payment-released: bool,
    lessee-rating: uint,
    lessor-rating: uint,
    dispute-raised: uint
  }
)

(define-map lease-payments
  { lease-id: uint }
  {
    total-amount: uint,
    marketplace-fee: uint,
    lessor-payment: uint,
    security-deposit: uint,
    payment-status: (string-ascii 20),
    escrowed-amount: uint,
    release-time: uint
  }
)

(define-map user-ratings
  { user: principal }
  {
    total-leases-as-lessee: uint,
    total-leases-as-lessor: uint,
    average-rating-as-lessee: uint,
    average-rating-as-lessor: uint,
    total-earnings: uint,
    total-spent: uint,
    reputation-score: uint
  }
)

(define-map dispute-cases
  { lease-id: uint }
  {
    raised-by: principal,
    reason: (string-ascii 200),
    evidence: (string-ascii 500),
    raised-at: uint,
    resolution: (string-ascii 200),
    resolved-by: principal,
    resolved-at: uint,
    compensation-amount: uint,
    status: (string-ascii 20)
  }
)

(define-map lease-performance
  { lease-id: uint }
  {
    planned-tasks: (list 10 (string-ascii 50)),
    completed-tasks: (list 10 (string-ascii 50)),
    flight-hours: uint,
    area-covered: uint,
    fuel-consumption: uint,
    weather-conditions: (string-ascii 100),
    performance-score: uint
  }
)

;; Read-only functions
(define-read-only (get-lease-offer (offer-id uint))
  (map-get? lease-offers { offer-id: offer-id })
)

(define-read-only (get-lease-agreement (lease-id uint))
  (map-get? lease-agreements { lease-id: lease-id })
)

(define-read-only (get-lease-payment (lease-id uint))
  (map-get? lease-payments { lease-id: lease-id })
)

(define-read-only (get-user-ratings (user principal))
  (map-get? user-ratings { user: user })
)

(define-read-only (get-dispute-case (lease-id uint))
  (map-get? dispute-cases { lease-id: lease-id })
)

(define-read-only (get-lease-performance (lease-id uint))
  (map-get? lease-performance { lease-id: lease-id })
)

(define-read-only (calculate-lease-cost (hourly-rate uint) (duration-minutes uint))
  (let ((duration-hours (/ (+ duration-minutes u59) u60))) ;; Round up to nearest hour
    (ok (* hourly-rate duration-hours))
  )
)

(define-read-only (calculate-total-fees (lease-cost uint))
  (let ((marketplace-fee (/ (* lease-cost marketplace-fee-rate) u10000))
        (security-deposit (/ (* lease-cost security-deposit-rate) u10000)))
    {
      total-cost: lease-cost,
      marketplace-fee: marketplace-fee,
      security-deposit: security-deposit,
      total-required: (+ lease-cost marketplace-fee security-deposit)
    }
  )
)

(define-read-only (is-lease-active (lease-id uint))
  (match (get-lease-agreement lease-id)
    lease-data (and
                 (or
                   (is-eq (get status lease-data) status-active)
                   (is-eq (get status lease-data) status-booked)
                 )
                 (< stacks-block-height (get end-time lease-data))
               )
    false
  )
)

(define-read-only (get-marketplace-stats)
  {
    total-leases: (var-get total-leases),
    total-offers: (var-get total-offers),
    total-volume: (var-get total-volume),
    marketplace-treasury: (var-get marketplace-treasury)
  }
)

;; Private functions
(define-private (is-valid-service-type (service-type (string-ascii 30)))
  (or
    (is-eq service-type service-monitoring)
    (or
      (is-eq service-type service-spraying)
      (or
        (is-eq service-type service-mapping)
        (is-eq service-type service-transport)
      )
    )
  )
)

(define-private (is-valid-lease-status (status (string-ascii 20)))
  (or
    (is-eq status status-offered)
    (or
      (is-eq status status-booked)
      (or
        (is-eq status status-active)
        (or
          (is-eq status status-completed)
          (or
            (is-eq status status-cancelled)
            (is-eq status status-disputed)
          )
        )
      )
    )
  )
)

(define-private (validate-lease-duration (duration-minutes uint))
  (and
    (>= duration-minutes min-lease-duration)
    (<= duration-minutes max-lease-duration)
  )
)

(define-private (update-user-rating (user principal) (new-rating uint) (is-lessee bool) (lease-cost uint))
  (let ((current-ratings (default-to
                         { total-leases-as-lessee: u0, total-leases-as-lessor: u0, average-rating-as-lessee: u0, average-rating-as-lessor: u0, total-earnings: u0, total-spent: u0, reputation-score: u0 }
                         (get-user-ratings user))))
    (if is-lessee
      ;; Update lessee stats
      (let ((total-lessee-leases (+ (get total-leases-as-lessee current-ratings) u1))
            (new-avg-rating (/ (+ (* (get average-rating-as-lessee current-ratings) (get total-leases-as-lessee current-ratings)) new-rating) total-lessee-leases)))
        (map-set user-ratings
          { user: user }
          {
            total-leases-as-lessee: total-lessee-leases,
            total-leases-as-lessor: (get total-leases-as-lessor current-ratings),
            average-rating-as-lessee: new-avg-rating,
            average-rating-as-lessor: (get average-rating-as-lessor current-ratings),
            total-earnings: (get total-earnings current-ratings),
            total-spent: (+ (get total-spent current-ratings) lease-cost),
            reputation-score: (+ (get reputation-score current-ratings) u10)
          }
        )
      )
      ;; Update lessor stats
      (let ((total-lessor-leases (+ (get total-leases-as-lessor current-ratings) u1))
            (new-avg-rating (/ (+ (* (get average-rating-as-lessor current-ratings) (get total-leases-as-lessor current-ratings)) new-rating) total-lessor-leases)))
        (map-set user-ratings
          { user: user }
          {
            total-leases-as-lessee: (get total-leases-as-lessee current-ratings),
            total-leases-as-lessor: total-lessor-leases,
            average-rating-as-lessee: (get average-rating-as-lessee current-ratings),
            average-rating-as-lessor: new-avg-rating,
            total-earnings: (+ (get total-earnings current-ratings) lease-cost),
            total-spent: (get total-spent current-ratings),
            reputation-score: (+ (get reputation-score current-ratings) u15)
          }
        )
      )
    )
    (ok true)
  )
)

;; Public functions
(define-public (create-lease-offer
  (drone-id uint)
  (hourly-rate uint)
  (min-duration uint)
  (max-duration uint)
  (service-types (list 5 (string-ascii 20)))
  (location (string-ascii 100))
  (availability-start uint)
  (availability-end uint)
  (requirements (string-ascii 200))
  )
  (let ((offer-id (var-get next-offer-id))
        (lessor tx-sender))
    ;; Validate inputs
    (asserts! (> hourly-rate u0) err-invalid-lease)
    (asserts! (validate-lease-duration min-duration) err-invalid-duration)
    (asserts! (validate-lease-duration max-duration) err-invalid-duration)
    (asserts! (<= min-duration max-duration) err-invalid-duration)
    (asserts! (> availability-end availability-start) err-invalid-lease)
    (asserts! (> (len service-types) u0) err-invalid-lease)
    
    ;; Create lease offer
    (map-set lease-offers
      { offer-id: offer-id }
      {
        drone-id: drone-id,
        lessor: lessor,
        hourly-rate: hourly-rate,
        min-duration: min-duration,
        max-duration: max-duration,
        service-types: service-types,
        location: location,
        availability-start: availability-start,
        availability-end: availability-end,
        requirements: requirements,
        created-at: stacks-block-height,
        is-active: true,
        total-bookings: u0
      }
    )
    
    ;; Update counters
    (var-set next-offer-id (+ offer-id u1))
    (var-set total-offers (+ (var-get total-offers) u1))
    
    (ok offer-id)
  )
)

(define-public (book-drone (offer-id uint) (duration-minutes uint) (service-type (string-ascii 30)) (location (string-ascii 100)))
  (let ((offer-data (unwrap! (get-lease-offer offer-id) err-not-found))
        (lease-id (var-get next-lease-id))
        (lessee tx-sender))
    ;; Validate booking
    (asserts! (get is-active offer-data) err-lease-not-active)
    (asserts! (validate-lease-duration duration-minutes) err-invalid-duration)
    (asserts! (and (>= duration-minutes (get min-duration offer-data)) (<= duration-minutes (get max-duration offer-data))) err-invalid-duration)
    (asserts! (is-valid-service-type service-type) err-invalid-lease)
    (asserts! (not (is-eq lessee (get lessor offer-data))) err-unauthorized)
    
    ;; Calculate costs
    (let ((lease-cost (unwrap! (calculate-lease-cost (get hourly-rate offer-data) duration-minutes) err-invalid-lease))
          (fee-calculation (calculate-total-fees lease-cost))
          (total-required (get total-required fee-calculation)))
      
      ;; Check lessee has sufficient funds
      (asserts! (>= (stx-get-balance lessee) total-required) err-insufficient-funds)
      
      ;; Transfer payment to escrow
      (try! (stx-transfer? total-required lessee (as-contract tx-sender)))
      
      ;; Create lease agreement
      (map-set lease-agreements
        { lease-id: lease-id }
        {
          offer-id: offer-id,
          drone-id: (get drone-id offer-data),
          lessor: (get lessor offer-data),
          lessee: lessee,
          start-time: stacks-block-height,
          end-time: (+ stacks-block-height (/ duration-minutes u10)), ;; Assuming 10 minutes per block
          duration-minutes: duration-minutes,
          hourly-rate: (get hourly-rate offer-data),
          total-cost: lease-cost,
          security-deposit: (get security-deposit fee-calculation),
          service-type: service-type,
          location: location,
          status: status-booked,
          created-at: stacks-block-height,
          started-at: u0,
          completed-at: u0,
          payment-released: false,
          lessee-rating: u0,
          lessor-rating: u0,
          dispute-raised: u0
        }
      )
      
      ;; Create payment record
      (map-set lease-payments
        { lease-id: lease-id }
        {
          total-amount: lease-cost,
          marketplace-fee: (get marketplace-fee fee-calculation),
          lessor-payment: (- lease-cost (get marketplace-fee fee-calculation)),
          security-deposit: (get security-deposit fee-calculation),
          payment-status: "escrowed",
          escrowed-amount: total-required,
          release-time: (+ stacks-block-height (/ duration-minutes u10))
        }
      )
      
      ;; Initialize performance tracking
      (map-set lease-performance
        { lease-id: lease-id }
        {
          planned-tasks: (list),
          completed-tasks: (list),
          flight-hours: u0,
          area-covered: u0,
          fuel-consumption: u0,
          weather-conditions: "",
          performance-score: u0
        }
      )
      
      ;; Update offer stats
      (map-set lease-offers
        { offer-id: offer-id }
        (merge offer-data { total-bookings: (+ (get total-bookings offer-data) u1) })
      )
      
      ;; Update counters
      (var-set next-lease-id (+ lease-id u1))
      (var-set total-leases (+ (var-get total-leases) u1))
      (var-set total-volume (+ (var-get total-volume) lease-cost))
      
      (ok lease-id)
    )
  )
)

(define-public (start-lease (lease-id uint))
  (let ((lease-data (unwrap! (get-lease-agreement lease-id) err-not-found))
        (caller tx-sender))
    (asserts! (is-eq caller (get lessor lease-data)) err-unauthorized)
    (asserts! (is-eq (get status lease-data) status-booked) err-lease-not-active)
    
    ;; Update lease status to active
    (map-set lease-agreements
      { lease-id: lease-id }
      (merge lease-data
        {
          status: status-active,
          started-at: stacks-block-height
        }
      )
    )
    
    (ok true)
  )
)

(define-public (complete-lease (lease-id uint) (flight-hours uint) (area-covered uint))
  (let ((lease-data (unwrap! (get-lease-agreement lease-id) err-not-found))
        (caller tx-sender))
    (asserts! (or (is-eq caller (get lessor lease-data)) (is-eq caller (get lessee lease-data))) err-unauthorized)
    (asserts! (is-eq (get status lease-data) status-active) err-lease-not-active)
    
    ;; Update lease as completed
    (map-set lease-agreements
      { lease-id: lease-id }
      (merge lease-data
        {
          status: status-completed,
          completed-at: stacks-block-height
        }
      )
    )
    
    ;; Update performance data
    (let ((performance-data (unwrap! (get-lease-performance lease-id) err-not-found)))
      (map-set lease-performance
        { lease-id: lease-id }
        (merge performance-data
          {
            flight-hours: flight-hours,
            area-covered: area-covered,
            performance-score: u100 ;; Default good performance
          }
        )
      )
    )
    
    (ok true)
  )
)

(define-public (release-payment (lease-id uint))
  (let ((lease-data (unwrap! (get-lease-agreement lease-id) err-not-found))
        (payment-data (unwrap! (get-lease-payment lease-id) err-not-found))
        (caller tx-sender))
    (asserts! (is-eq (get status lease-data) status-completed) err-lease-not-active)
    (asserts! (not (get payment-released lease-data)) err-payment-failed)
    (asserts! (or (is-eq caller (get lessee lease-data)) (>= stacks-block-height (get release-time payment-data))) err-unauthorized)
    
    ;; Release payment to lessor
    (try! (as-contract (stx-transfer? (get lessor-payment payment-data) tx-sender (get lessor lease-data))))
    
    ;; Release security deposit back to lessee
    (try! (as-contract (stx-transfer? (get security-deposit payment-data) tx-sender (get lessee lease-data))))
    
    ;; Keep marketplace fee
    (var-set marketplace-treasury (+ (var-get marketplace-treasury) (get marketplace-fee payment-data)))
    
    ;; Mark payment as released
    (map-set lease-agreements
      { lease-id: lease-id }
      (merge lease-data { payment-released: true })
    )
    
    (map-set lease-payments
      { lease-id: lease-id }
      (merge payment-data { payment-status: "released" })
    )
    
    (ok true)
  )
)

(define-public (rate-counterparty (lease-id uint) (rating uint) (is-rating-lessor bool))
  (let ((lease-data (unwrap! (get-lease-agreement lease-id) err-not-found))
        (caller tx-sender))
    (asserts! (is-eq (get status lease-data) status-completed) err-lease-not-active)
    (asserts! (and (>= rating u1) (<= rating u5)) err-invalid-rating)
    
    (if is-rating-lessor
      ;; Lessee rating lessor
      (begin
        (asserts! (is-eq caller (get lessee lease-data)) err-unauthorized)
        (asserts! (is-eq (get lessor-rating lease-data) u0) err-already-rated)
        
        (map-set lease-agreements
          { lease-id: lease-id }
          (merge lease-data { lessor-rating: rating })
        )
        
        (let ((rating-result (update-user-rating (get lessor lease-data) rating false (get total-cost lease-data)))) true)
      )
      ;; Lessor rating lessee
      (begin
        (asserts! (is-eq caller (get lessor lease-data)) err-unauthorized)
        (asserts! (is-eq (get lessee-rating lease-data) u0) err-already-rated)
        
        (map-set lease-agreements
          { lease-id: lease-id }
          (merge lease-data { lessee-rating: rating })
        )
        
        (let ((rating-result (update-user-rating (get lessee lease-data) rating true (get total-cost lease-data)))) true)
      )
    )
    
    (ok true)
  )
)

(define-public (raise-dispute (lease-id uint) (reason (string-ascii 200)) (evidence (string-ascii 500)))
  (let ((lease-data (unwrap! (get-lease-agreement lease-id) err-not-found))
        (caller tx-sender))
    (asserts! (or (is-eq caller (get lessor lease-data)) (is-eq caller (get lessee lease-data))) err-unauthorized)
    (asserts! (not (is-eq (get status lease-data) status-completed)) err-lease-not-active)
    (asserts! (is-eq (get dispute-raised lease-data) u0) err-lease-active)
    
    ;; Create dispute case
    (map-set dispute-cases
      { lease-id: lease-id }
      {
        raised-by: caller,
        reason: reason,
        evidence: evidence,
        raised-at: stacks-block-height,
        resolution: "",
        resolved-by: contract-owner,
        resolved-at: u0,
        compensation-amount: u0,
        status: "open"
      }
    )
    
    ;; Update lease status
    (map-set lease-agreements
      { lease-id: lease-id }
      (merge lease-data
        {
          status: status-disputed,
          dispute-raised: stacks-block-height
        }
      )
    )
    
    (ok true)
  )
)

(define-public (cancel-offer (offer-id uint))
  (let ((offer-data (unwrap! (get-lease-offer offer-id) err-not-found))
        (caller tx-sender))
    (asserts! (is-eq caller (get lessor offer-data)) err-unauthorized)
    (asserts! (get is-active offer-data) err-lease-not-active)
    
    (map-set lease-offers
      { offer-id: offer-id }
      (merge offer-data { is-active: false })
    )
    
    (ok true)
  )
)

;; Owner-only functions
(define-public (resolve-dispute (lease-id uint) (resolution (string-ascii 200)) (compensation-to-lessee uint))
  (let ((dispute-data (unwrap! (get-dispute-case lease-id) err-not-found))
        (lease-data (unwrap! (get-lease-agreement lease-id) err-not-found))
        (payment-data (unwrap! (get-lease-payment lease-id) err-not-found)))
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status dispute-data) "open") err-lease-not-active)
    
    ;; Resolve dispute
    (map-set dispute-cases
      { lease-id: lease-id }
      (merge dispute-data
        {
          resolution: resolution,
          resolved-by: tx-sender,
          resolved-at: stacks-block-height,
          compensation-amount: compensation-to-lessee,
          status: "resolved"
        }
      )
    )
    
    ;; Handle compensation if any
    (if (> compensation-to-lessee u0)
      (try! (as-contract (stx-transfer? compensation-to-lessee tx-sender (get lessee lease-data))))
      true
    )
    
    ;; Update lease status
    (map-set lease-agreements
      { lease-id: lease-id }
      (merge lease-data { status: status-completed })
    )
    
    (ok true)
  )
)

(define-public (emergency-cancel-lease (lease-id uint))
  (let ((lease-data (unwrap! (get-lease-agreement lease-id) err-not-found))
        (payment-data (unwrap! (get-lease-payment lease-id) err-not-found)))
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    ;; Refund lessee
    (try! (as-contract (stx-transfer? (get escrowed-amount payment-data) tx-sender (get lessee lease-data))))
    
    ;; Update lease status
    (map-set lease-agreements
      { lease-id: lease-id }
      (merge lease-data { status: status-cancelled })
    )
    
    (ok true)
  )
)

;; title: lease-marketplace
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

