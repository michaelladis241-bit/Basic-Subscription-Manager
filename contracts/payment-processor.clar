;; title: payment-processor
;; version: 1.0.0
;; summary: Handle recurring payments and subscription renewals for subscription management
;; description: This contract processes payments, manages payment schedules, handles refunds,
;;              and provides comprehensive payment tracking for subscription services.

;; Error constants
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_INSUFFICIENT_FUNDS (err u201))
(define-constant ERR_PAYMENT_NOT_FOUND (err u202))
(define-constant ERR_PAYMENT_ALREADY_PROCESSED (err u203))
(define-constant ERR_INVALID_AMOUNT (err u204))
(define-constant ERR_PAYMENT_EXPIRED (err u205))
(define-constant ERR_REFUND_NOT_ALLOWED (err u206))
(define-constant ERR_PAYMENT_METHOD_INVALID (err u207))
(define-constant ERR_SUBSCRIPTION_NOT_FOUND (err u208))
(define-constant ERR_PAYMENT_FAILED (err u209))

;; Payment status constants
(define-constant PAYMENT_PENDING "PENDING")
(define-constant PAYMENT_COMPLETED "COMPLETED")
(define-constant PAYMENT_FAILED "FAILED")
(define-constant PAYMENT_REFUNDED "REFUNDED")
(define-constant PAYMENT_CANCELLED "CANCELLED")
(define-constant PAYMENT_PROCESSING "PROCESSING")

;; Payment method constants
(define-constant METHOD_STX "STX")
(define-constant METHOD_CREDIT_CARD "CREDIT_CARD")
(define-constant METHOD_BANK_TRANSFER "BANK_TRANSFER")
(define-constant METHOD_CRYPTO "CRYPTO")
(define-constant METHOD_WALLET "WALLET")

;; Payment type constants
(define-constant TYPE_SUBSCRIPTION "SUBSCRIPTION")
(define-constant TYPE_RENEWAL "RENEWAL")
(define-constant TYPE_UPGRADE "UPGRADE")
(define-constant TYPE_DOWNGRADE "DOWNGRADE")
(define-constant TYPE_REFUND "REFUND")

;; Time constants
(define-constant GRACE_PERIOD u7) ;; 7 days grace period
(define-constant RETRY_ATTEMPTS u3) ;; Maximum retry attempts
(define-constant REFUND_WINDOW u30) ;; 30 days refund window

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; Global payment tracking
(define-data-var payment-id-counter uint u0)
(define-data-var total-payments-processed uint u0)
(define-data-var total-payment-volume uint u0)
(define-data-var total-refunds-issued uint u0)
(define-data-var total-failed-payments uint u0)
(define-data-var processing-fee-rate uint u250) ;; 2.5% in basis points

;; Payment records
(define-map payment-records
  { payment-id: uint }
  {
    subscription-id: uint,
    user: principal,
    amount: uint,
    payment-method: (string-ascii 20),
    payment-type: (string-ascii 20),
    status: (string-ascii 20),
    transaction-hash: (optional (string-ascii 64)),
    payment-date: uint,
    due-date: uint,
    processing-fee: uint,
    retry-count: uint,
    failure-reason: (optional (string-utf8 200)),
    refund-date: (optional uint),
    refund-amount: (optional uint),
    metadata: (string-utf8 500)
  }
)

;; Recurring payment schedules
(define-map payment-schedules
  { subscription-id: uint }
  {
    user: principal,
    amount: uint,
    billing-cycle: uint,
    next-payment-date: uint,
    payment-method: (string-ascii 20),
    auto-pay-enabled: bool,
    retry-policy: {
      max-attempts: uint,
      retry-interval: uint,
      escalation-enabled: bool
    },
    payment-history: (list 12 uint), ;; Last 12 payment IDs
    total-payments: uint,
    failed-payments: uint,
    last-successful-payment: (optional uint)
  }
)

;; Payment methods for users
(define-map user-payment-methods
  { user: principal, method-id: uint }
  {
    method-type: (string-ascii 20),
    method-details: (string-utf8 200), ;; Encrypted/hashed details
    is-default: bool,
    is-active: bool,
    added-date: uint,
    last-used: (optional uint),
    verification-status: (string-ascii 20)
  }
)

;; Payment disputes and chargebacks
(define-map payment-disputes
  { dispute-id: uint }
  {
    payment-id: uint,
    user: principal,
    dispute-reason: (string-utf8 300),
    dispute-date: uint,
    status: (string-ascii 20),
    resolution: (optional (string-utf8 500)),
    resolution-date: (optional uint),
    amount-disputed: uint,
    evidence-submitted: bool
  }
)

;; Refund requests and processing
(define-map refund-requests
  { refund-id: uint }
  {
    payment-id: uint,
    user: principal,
    requested-amount: uint,
    refund-reason: (string-utf8 300),
    request-date: uint,
    status: (string-ascii 20),
    processed-date: (optional uint),
    processed-amount: (optional uint),
    processing-notes: (optional (string-utf8 300)),
    approved-by: (optional principal)
  }
)

;; Payment gateway configurations
(define-map payment-gateways
  { gateway-id: (string-ascii 50) }
  {
    gateway-name: (string-utf8 100),
    supported-methods: (list 10 (string-ascii 20)),
    processing-fee: uint,
    currency-support: (list 10 (string-ascii 10)),
    active: bool,
    api-endpoint: (string-utf8 200),
    webhook-url: (string-utf8 200),
    configuration-date: uint
  }
)

;; Payment analytics and metrics
(define-map payment-analytics
  { period: uint }
  {
    total-volume: uint,
    total-transactions: uint,
    success-rate: uint,
    average-transaction-value: uint,
    failed-payment-rate: uint,
    refund-rate: uint,
    chargeback-rate: uint,
    processing-fees-collected: uint
  }
)

;; Fraud detection and prevention
(define-map fraud-detection
  { user: principal }
  {
    risk-score: uint,
    failed-attempts: uint,
    suspicious-activity: bool,
    last-assessment: uint,
    blocked: bool,
    whitelist-status: bool
  }
)

;; Payment notifications
(define-map payment-notifications
  { notification-id: uint }
  {
    user: principal,
    notification-type: (string-ascii 30),
    payment-id: (optional uint),
    message: (string-utf8 300),
    sent-date: uint,
    read-status: bool,
    action-required: bool
  }
)

;; Authorized payment processors
(define-map payment-processors
  principal
  {
    processor-name: (string-utf8 100),
    permissions: (list 10 (string-ascii 30)),
    processing-limit: uint,
    active: bool,
    added-date: uint
  }
)

;; Global counters for various entities
(define-data-var method-counter uint u0)
(define-data-var dispute-counter uint u0)
(define-data-var refund-counter uint u0)
(define-data-var notification-counter uint u0)

;; Core payment processing functions

;; Process a subscription payment
(define-public (process-subscription-payment
    (subscription-id uint)
    (amount uint)
    (payment-method (string-ascii 20))
    (metadata (string-utf8 500))
  )
  (let (
    (user tx-sender)
    (payment-id (+ (var-get payment-id-counter) u1))
    (current-block stacks-block-height)
    (processing-fee (calculate-processing-fee amount))
    (total-amount (+ amount processing-fee))
  )
    ;; Validation checks
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (is-valid-payment-method payment-method) ERR_PAYMENT_METHOD_INVALID)
    (asserts! (>= (stx-get-balance user) total-amount) ERR_INSUFFICIENT_FUNDS)
    (asserts! (not (is-user-blocked user)) ERR_UNAUTHORIZED)
    
    ;; Process the payment
    (let (
      (payment-result (unwrap! (execute-payment user total-amount payment-method) ERR_PAYMENT_FAILED))
    )
      
      ;; Record the payment
      (map-set payment-records
        { payment-id: payment-id }
        {
          subscription-id: subscription-id,
          user: user,
          amount: amount,
          payment-method: payment-method,
          payment-type: TYPE_SUBSCRIPTION,
          status: PAYMENT_COMPLETED,
          transaction-hash: (some payment-result),
          payment-date: current-block,
          due-date: current-block,
          processing-fee: processing-fee,
          retry-count: u0,
          failure-reason: none,
          refund-date: none,
          refund-amount: none,
          metadata: metadata
        }
      )
      
      ;; Update payment schedule
      (update-payment-schedule subscription-id payment-id)
      
      ;; Update analytics
      (update-payment-analytics amount true)
      
      ;; Update global counters
      (var-set payment-id-counter payment-id)
      (var-set total-payments-processed (+ (var-get total-payments-processed) u1))
      (var-set total-payment-volume (+ (var-get total-payment-volume) amount))
      
      ;; Send notification
      (send-payment-notification user "PAYMENT_SUCCESS" (some payment-id))
      
      (ok payment-id)
    )
  )
)

;; Setup recurring payment schedule
(define-public (setup-recurring-payment
    (subscription-id uint)
    (amount uint)
    (billing-cycle uint)
    (payment-method (string-ascii 20))
    (auto-pay bool)
  )
  (let (
    (user tx-sender)
    (next-payment (+ stacks-block-height billing-cycle))
  )
    ;; Validation checks
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (> billing-cycle u0) ERR_INVALID_AMOUNT)
    (asserts! (is-valid-payment-method payment-method) ERR_PAYMENT_METHOD_INVALID)
    
    ;; Create payment schedule
    (map-set payment-schedules
      { subscription-id: subscription-id }
      {
        user: user,
        amount: amount,
        billing-cycle: billing-cycle,
        next-payment-date: next-payment,
        payment-method: payment-method,
        auto-pay-enabled: auto-pay,
        retry-policy: {
          max-attempts: RETRY_ATTEMPTS,
          retry-interval: u1, ;; 1 day
          escalation-enabled: true
        },
        payment-history: (list),
        total-payments: u0,
        failed-payments: u0,
        last-successful-payment: none
      }
    )
    
    (ok "Recurring payment schedule created")
  )
)

;; Process recurring payment
(define-public (process-recurring-payment (subscription-id uint))
  (let (
    (schedule (unwrap! (map-get? payment-schedules { subscription-id: subscription-id }) ERR_SUBSCRIPTION_NOT_FOUND))
    (user (get user schedule))
    (amount (get amount schedule))
    (processing-fee (calculate-processing-fee amount))
    (total-amount (+ amount processing-fee))
  )
    ;; Check if payment is due
    (asserts! (<= (get next-payment-date schedule) stacks-block-height) ERR_PAYMENT_NOT_FOUND)
    (asserts! (get auto-pay-enabled schedule) ERR_UNAUTHORIZED)
    
    ;; Check user funds and fraud status
    (asserts! (>= (stx-get-balance user) total-amount) ERR_INSUFFICIENT_FUNDS)
    (asserts! (not (is-user-blocked user)) ERR_UNAUTHORIZED)
    
    ;; Process the recurring payment
    (let (
      (payment-result (unwrap! (execute-payment user total-amount (get payment-method schedule)) ERR_PAYMENT_FAILED))
      (payment-id (+ (var-get payment-id-counter) u1))
    )
      ;; Record successful payment
      (map-set payment-records
        { payment-id: payment-id }
        {
          subscription-id: subscription-id,
          user: user,
          amount: amount,
          payment-method: (get payment-method schedule),
          payment-type: TYPE_RENEWAL,
          status: PAYMENT_COMPLETED,
          transaction-hash: (some payment-result),
          payment-date: stacks-block-height,
          due-date: (get next-payment-date schedule),
          processing-fee: processing-fee,
          retry-count: u0,
          failure-reason: none,
          refund-date: none,
          refund-amount: none,
          metadata: u"Recurring payment processed"
        }
      )
      
      ;; Update payment schedule
      (map-set payment-schedules
        { subscription-id: subscription-id }
        (merge schedule {
          next-payment-date: (+ stacks-block-height (get billing-cycle schedule)),
          total-payments: (+ (get total-payments schedule) u1),
          last-successful-payment: (some payment-id),
          payment-history: (unwrap-panic (as-max-len? (append (get payment-history schedule) payment-id) u12))
        })
      )
      
      ;; Update counters
      (var-set payment-id-counter payment-id)
      (var-set total-payments-processed (+ (var-get total-payments-processed) u1))
      (var-set total-payment-volume (+ (var-get total-payment-volume) amount))
      
      (ok payment-id)
    )
  )
)

;; Request refund for a payment
(define-public (request-refund
    (payment-id uint)
    (refund-amount uint)
    (reason (string-utf8 300))
  )
  (let (
    (user tx-sender)
    (payment (unwrap! (map-get? payment-records { payment-id: payment-id }) ERR_PAYMENT_NOT_FOUND))
    (refund-id (+ (var-get refund-counter) u1))
  )
    ;; Validation checks
    (asserts! (is-eq user (get user payment)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status payment) PAYMENT_COMPLETED) ERR_PAYMENT_ALREADY_PROCESSED)
    (asserts! (<= refund-amount (get amount payment)) ERR_INVALID_AMOUNT)
    (asserts! (< (- stacks-block-height (get payment-date payment)) REFUND_WINDOW) ERR_REFUND_NOT_ALLOWED)
    
    ;; Create refund request
    (map-set refund-requests
      { refund-id: refund-id }
      {
        payment-id: payment-id,
        user: user,
        requested-amount: refund-amount,
        refund-reason: reason,
        request-date: stacks-block-height,
        status: "PENDING",
        processed-date: none,
        processed-amount: none,
        processing-notes: none,
        approved-by: none
      }
    )
    
    ;; Update counter
    (var-set refund-counter refund-id)
    
    ;; Send notification
    (send-payment-notification user "REFUND_REQUESTED" (some payment-id))
    
    (ok refund-id)
  )
)

;; Process refund (admin function)
(define-public (process-refund
    (refund-id uint)
    (approved bool)
    (processing-notes (string-utf8 300))
  )
  (let (
    (processor tx-sender)
    (refund-request (unwrap! (map-get? refund-requests { refund-id: refund-id }) ERR_PAYMENT_NOT_FOUND))
    (payment (unwrap! (map-get? payment-records { payment-id: (get payment-id refund-request) }) ERR_PAYMENT_NOT_FOUND))
  )
    ;; Authorization check
    (asserts! (or (is-eq processor CONTRACT_OWNER) (is-authorized-processor processor)) ERR_UNAUTHORIZED)
    
    (if approved
        ;; Process approved refund
        (begin
          ;; Execute refund transaction
          (try! (stx-transfer? (get requested-amount refund-request) (as-contract tx-sender) (get user refund-request)))
          
          ;; Update payment record
          (map-set payment-records
            { payment-id: (get payment-id refund-request) }
            (merge payment {
              status: PAYMENT_REFUNDED,
              refund-date: (some stacks-block-height),
              refund-amount: (some (get requested-amount refund-request))
            })
          )
          
          ;; Update refund request
          (map-set refund-requests
            { refund-id: refund-id }
            (merge refund-request {
              status: "APPROVED",
              processed-date: (some stacks-block-height),
              processed-amount: (some (get requested-amount refund-request)),
              processing-notes: (some processing-notes),
              approved-by: (some processor)
            })
          )
          
          ;; Update global counters
          (var-set total-refunds-issued (+ (var-get total-refunds-issued) u1))
          
          ;; Send notification
          (send-payment-notification (get user refund-request) "REFUND_PROCESSED" (some (get payment-id refund-request)))
          
          (ok "Refund processed successfully")
        )
        ;; Reject refund
        (begin
          (map-set refund-requests
            { refund-id: refund-id }
            (merge refund-request {
              status: "REJECTED",
              processed-date: (some stacks-block-height),
              processing-notes: (some processing-notes),
              approved-by: (some processor)
            })
          )
          
          ;; Send notification
          (send-payment-notification (get user refund-request) "REFUND_REJECTED" (some (get payment-id refund-request)))
          
          (ok "Refund request rejected")
        )
    )
  )
)

;; Private helper functions

;; Execute payment transaction
(define-private (execute-payment (user principal) (amount uint) (method (string-ascii 20)))
  (if (is-eq method METHOD_STX)
      (match (stx-transfer? amount user (as-contract tx-sender))
        success (ok "payment-success-hash")
        error (err ERR_PAYMENT_FAILED)
      )
      (ok "external-payment-hash") ;; Placeholder for external payment integration
  )
)

;; Calculate processing fee
(define-private (calculate-processing-fee (amount uint))
  (/ (* amount (var-get processing-fee-rate)) u10000)
)

;; Validate payment method
(define-private (is-valid-payment-method (method (string-ascii 20)))
  (or (is-eq method METHOD_STX)
      (or (is-eq method METHOD_CREDIT_CARD)
          (or (is-eq method METHOD_BANK_TRANSFER)
              (is-eq method METHOD_CRYPTO))))
)

;; Check if user is blocked for fraud
(define-private (is-user-blocked (user principal))
  (match (map-get? fraud-detection { user: user })
    some-fraud (get blocked some-fraud)
    false
  )
)

;; Handle payment failure
(define-private (handle-payment-failure (subscription-id uint) (reason (string-utf8 200)))
  (let (
    (schedule (unwrap-panic (map-get? payment-schedules { subscription-id: subscription-id })))
    (payment-id (+ (var-get payment-id-counter) u1))
  )
    ;; Record failed payment
    (map-set payment-records
      { payment-id: payment-id }
      {
        subscription-id: subscription-id,
        user: (get user schedule),
        amount: (get amount schedule),
        payment-method: (get payment-method schedule),
        payment-type: TYPE_RENEWAL,
        status: PAYMENT_FAILED,
        transaction-hash: none,
        payment-date: stacks-block-height,
        due-date: (get next-payment-date schedule),
        processing-fee: u0,
        retry-count: u0,
        failure-reason: (some reason),
        refund-date: none,
        refund-amount: none,
        metadata: u"Recurring payment failed"
      }
    )
    
    ;; Update schedule with failure
    (map-set payment-schedules
      { subscription-id: subscription-id }
      (merge schedule {
        failed-payments: (+ (get failed-payments schedule) u1)
      })
    )
    
    ;; Update global counters
    (var-set payment-id-counter payment-id)
    (var-set total-failed-payments (+ (var-get total-failed-payments) u1))
    
    ;; Send failure notification
    (send-payment-notification (get user schedule) "PAYMENT_FAILED" (some payment-id))
    
    (err ERR_PAYMENT_FAILED)
  )
)

;; Update payment schedule after successful payment
(define-private (update-payment-schedule (subscription-id uint) (payment-id uint))
  (match (map-get? payment-schedules { subscription-id: subscription-id })
    some-schedule (
      begin
        (map-set payment-schedules
          { subscription-id: subscription-id }
          (merge some-schedule {
            total-payments: (+ (get total-payments some-schedule) u1),
            last-successful-payment: (some payment-id),
            payment-history: (unwrap-panic (as-max-len? (append (get payment-history some-schedule) payment-id) u12))
          })
        )
        true
      )
    false
  )
)

;; Update payment analytics
(define-private (update-payment-analytics (amount uint) (success bool))
  (let (
    (current-period (get-current-period))
    (current-analytics (default-to {
      total-volume: u0,
      total-transactions: u0,
      success-rate: u100,
      average-transaction-value: u0,
      failed-payment-rate: u0,
      refund-rate: u0,
      chargeback-rate: u0,
      processing-fees-collected: u0
    } (map-get? payment-analytics { period: current-period })))
  )
    (map-set payment-analytics
      { period: current-period }
      (merge current-analytics {
        total-volume: (+ (get total-volume current-analytics) (if success amount u0)),
        total-transactions: (+ (get total-transactions current-analytics) u1)
      })
    )
    true
  )
)

;; Send payment notification
(define-private (send-payment-notification (user principal) (type (string-ascii 30)) (payment-id (optional uint)))
  (let (
    (notification-id (+ (var-get notification-counter) u1))
    (message (get-notification-message type))
  )
    (map-set payment-notifications
      { notification-id: notification-id }
      {
        user: user,
        notification-type: type,
        payment-id: payment-id,
        message: message,
        sent-date: stacks-block-height,
        read-status: false,
        action-required: (or (is-eq type "PAYMENT_FAILED") (is-eq type "REFUND_REQUESTED"))
      }
    )
    (var-set notification-counter notification-id)
    true
  )
)

;; Get notification message based on type
(define-private (get-notification-message (type (string-ascii 30)))
  (if (is-eq type "PAYMENT_SUCCESS")
      u"Your payment has been processed successfully"
      (if (is-eq type "PAYMENT_FAILED")
          u"Your payment could not be processed"
          u"Payment notification"))
)

;; Get current analytics period
(define-private (get-current-period)
  (/ stacks-block-height u4320) ;; Monthly periods
)

;; Check if user is authorized processor
(define-private (is-authorized-processor (user principal))
  (match (map-get? payment-processors user)
    some-processor (get active some-processor)
    false
  )
)

;; Read-only functions

;; Get payment record details
(define-read-only (get-payment-record (payment-id uint))
  (map-get? payment-records { payment-id: payment-id })
)

;; Get payment schedule for subscription
(define-read-only (get-payment-schedule (subscription-id uint))
  (map-get? payment-schedules { subscription-id: subscription-id })
)

;; Get user's payment methods
(define-read-only (get-user-payment-method (user principal) (method-id uint))
  (map-get? user-payment-methods { user: user, method-id: method-id })
)

;; Get refund request details
(define-read-only (get-refund-request (refund-id uint))
  (map-get? refund-requests { refund-id: refund-id })
)

;; Get payment analytics for period
(define-read-only (get-payment-analytics (period uint))
  (map-get? payment-analytics { period: period })
)

;; Get system payment statistics
(define-read-only (get-payment-stats)
  {
    total-payments-processed: (var-get total-payments-processed),
    total-payment-volume: (var-get total-payment-volume),
    total-refunds-issued: (var-get total-refunds-issued),
    total-failed-payments: (var-get total-failed-payments),
    processing-fee-rate: (var-get processing-fee-rate)
  }
)

;; Get user's payment notifications
(define-read-only (get-payment-notification (notification-id uint))
  (map-get? payment-notifications { notification-id: notification-id })
)

;; Check if payment is overdue
(define-read-only (is-payment-overdue (subscription-id uint))
  (match (map-get? payment-schedules { subscription-id: subscription-id })
    some-schedule (> stacks-block-height (+ (get next-payment-date some-schedule) GRACE_PERIOD))
    false
  )
)
