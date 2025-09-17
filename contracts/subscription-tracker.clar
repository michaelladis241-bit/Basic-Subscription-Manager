;; title: subscription-tracker
;; version: 1.0.0
;; summary: Track active subscriptions and payment schedules for subscription management
;; description: This contract manages subscription plans, user subscriptions, access control,
;;              and provides comprehensive tracking for subscription-based services.

;; Error constants
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_ALREADY_EXISTS (err u102))
(define-constant ERR_INVALID_INPUT (err u103))
(define-constant ERR_SUBSCRIPTION_EXPIRED (err u104))
(define-constant ERR_SUBSCRIPTION_SUSPENDED (err u105))
(define-constant ERR_INSUFFICIENT_BALANCE (err u106))
(define-constant ERR_PLAN_INACTIVE (err u107))

;; Subscription status constants
(define-constant STATUS_ACTIVE "ACTIVE")
(define-constant STATUS_EXPIRED "EXPIRED")
(define-constant STATUS_CANCELLED "CANCELLED")
(define-constant STATUS_SUSPENDED "SUSPENDED")
(define-constant STATUS_PENDING "PENDING")

;; Plan type constants
(define-constant PLAN_BASIC "BASIC")
(define-constant PLAN_PREMIUM "PREMIUM")
(define-constant PLAN_ENTERPRISE "ENTERPRISE")
(define-constant PLAN_TRIAL "TRIAL")

;; Billing cycle constants
(define-constant CYCLE_MONTHLY u30)
(define-constant CYCLE_QUARTERLY u90)
(define-constant CYCLE_YEARLY u365)
(define-constant CYCLE_WEEKLY u7)

;; Access level constants
(define-constant ACCESS_READ u1)
(define-constant ACCESS_WRITE u2)
(define-constant ACCESS_ADMIN u3)
(define-constant ACCESS_FULL u4)

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; Global counters
(define-data-var subscription-id-counter uint u0)
(define-data-var plan-id-counter uint u0)
(define-data-var total-subscriptions uint u0)
(define-data-var total-active-subscriptions uint u0)
(define-data-var total-revenue uint u0)

;; Subscription plans configuration
(define-map subscription-plans
  { plan-id: uint }
  {
    plan-name: (string-utf8 100),
    plan-type: (string-ascii 20),
    description: (string-utf8 500),
    price: uint,
    billing-cycle: uint,
    features: (list 10 (string-utf8 100)),
    max-users: uint,
    access-level: uint,
    trial-period: uint,
    active: bool,
    created-by: principal,
    created-date: uint
  }
)

;; User subscriptions tracking
(define-map user-subscriptions
  { subscription-id: uint }
  {
    user: principal,
    plan-id: uint,
    status: (string-ascii 20),
    start-date: uint,
    end-date: uint,
    next-payment-date: uint,
    payment-amount: uint,
    payments-made: uint,
    auto-renew: bool,
    created-date: uint,
    last-updated: uint,
    cancellation-date: (optional uint),
    suspension-reason: (optional (string-utf8 200))
  }
)

;; User subscription mapping for quick lookup
(define-map user-active-subscription
  principal
  { subscription-id: uint, plan-id: uint }
)

;; Subscription usage tracking
(define-map subscription-usage
  { subscription-id: uint, period: uint }
  {
    usage-count: uint,
    feature-usage: (list 10 uint),
    last-access: uint,
    data-consumed: uint,
    api-calls: uint
  }
)

;; Access permissions per subscription
(define-map subscription-permissions
  { subscription-id: uint }
  {
    features-enabled: (list 20 (string-ascii 50)),
    access-level: uint,
    custom-limits: (list 10 uint),
    special-permissions: (list 5 (string-ascii 30))
  }
)

;; Plan analytics and metrics
(define-map plan-analytics
  { plan-id: uint }
  {
    total-subscribers: uint,
    active-subscribers: uint,
    monthly-revenue: uint,
    churn-rate: uint,
    average-lifetime: uint,
    upgrade-rate: uint,
    downgrade-rate: uint
  }
)

;; Subscription notifications and alerts
(define-map subscription-alerts
  { subscription-id: uint }
  {
    payment-due-alerts: bool,
    expiration-alerts: bool,
    usage-limit-alerts: bool,
    renewal-reminders: bool,
    last-notification: uint
  }
)

;; Service integrations
(define-map service-integrations
  { service-id: (string-ascii 50) }
  {
    service-name: (string-utf8 100),
    required-plan-level: uint,
    api-endpoint: (string-utf8 200),
    webhook-url: (string-utf8 200),
    active: bool,
    integration-date: uint
  }
)

;; Authorized administrators
(define-map admins
  principal
  {
    admin-level: uint,
    permissions: (list 10 (string-ascii 30)),
    added-by: principal,
    added-date: uint,
    active: bool
  }
)

;; Core subscription management functions

;; Create a new subscription plan
(define-public (create-subscription-plan
    (plan-name (string-utf8 100))
    (plan-type (string-ascii 20))
    (description (string-utf8 500))
    (price uint)
    (billing-cycle uint)
    (features (list 10 (string-utf8 100)))
    (max-users uint)
    (access-level uint)
    (trial-period uint)
  )
  (let (
    (plan-id (+ (var-get plan-id-counter) u1))
    (caller tx-sender)
  )
    ;; Authorization check
    (asserts! (or (is-eq caller CONTRACT_OWNER) (is-admin caller)) ERR_UNAUTHORIZED)
    
    ;; Input validation
    (asserts! (> (len plan-name) u0) ERR_INVALID_INPUT)
    (asserts! (> price u0) ERR_INVALID_INPUT)
    (asserts! (> billing-cycle u0) ERR_INVALID_INPUT)
    (asserts! (> access-level u0) ERR_INVALID_INPUT)
    
    ;; Create the subscription plan
    (map-set subscription-plans
      { plan-id: plan-id }
      {
        plan-name: plan-name,
        plan-type: plan-type,
        description: description,
        price: price,
        billing-cycle: billing-cycle,
        features: features,
        max-users: max-users,
        access-level: access-level,
        trial-period: trial-period,
        active: true,
        created-by: caller,
        created-date: stacks-block-height
      }
    )
    
    ;; Initialize plan analytics
    (map-set plan-analytics
      { plan-id: plan-id }
      {
        total-subscribers: u0,
        active-subscribers: u0,
        monthly-revenue: u0,
        churn-rate: u0,
        average-lifetime: u0,
        upgrade-rate: u0,
        downgrade-rate: u0
      }
    )
    
    ;; Update global counter
    (var-set plan-id-counter plan-id)
    
    (ok plan-id)
  )
)

;; Subscribe user to a plan
(define-public (subscribe-to-plan
    (plan-id uint)
    (payment-amount uint)
    (auto-renew bool)
  )
  (let (
    (user tx-sender)
    (subscription-id (+ (var-get subscription-id-counter) u1))
    (plan (unwrap! (map-get? subscription-plans { plan-id: plan-id }) ERR_NOT_FOUND))
    (current-block stacks-block-height)
  )
    ;; Validation checks
    (asserts! (get active plan) ERR_PLAN_INACTIVE)
    (asserts! (>= payment-amount (get price plan)) ERR_INSUFFICIENT_BALANCE)
    (asserts! (is-none (map-get? user-active-subscription user)) ERR_ALREADY_EXISTS)
    
    ;; Calculate subscription dates
    (let (
      (trial-end (+ current-block (get trial-period plan)))
      (subscription-end (+ current-block (get billing-cycle plan)))
      (next-payment (if (> (get trial-period plan) u0) trial-end subscription-end))
    )
      
      ;; Create user subscription
      (map-set user-subscriptions
        { subscription-id: subscription-id }
        {
          user: user,
          plan-id: plan-id,
          status: STATUS_ACTIVE,
          start-date: current-block,
          end-date: subscription-end,
          next-payment-date: next-payment,
          payment-amount: (get price plan),
          payments-made: u1,
          auto-renew: auto-renew,
          created-date: current-block,
          last-updated: current-block,
          cancellation-date: none,
          suspension-reason: none
        }
      )
      
      ;; Map user to active subscription
      (map-set user-active-subscription
        user
        { subscription-id: subscription-id, plan-id: plan-id }
      )
      
      ;; Set up subscription permissions
      (map-set subscription-permissions
        { subscription-id: subscription-id }
        {
          features-enabled: (filter-features (get features plan)),
          access-level: (get access-level plan),
          custom-limits: (list),
          special-permissions: (list)
        }
      )
      
      ;; Set up subscription alerts
      (map-set subscription-alerts
        { subscription-id: subscription-id }
        {
          payment-due-alerts: true,
          expiration-alerts: true,
          usage-limit-alerts: true,
          renewal-reminders: true,
          last-notification: u0
        }
      )
      
      ;; Update analytics
      (update-plan-analytics plan-id "SUBSCRIBE")
      
      ;; Update global counters
      (var-set subscription-id-counter subscription-id)
      (var-set total-subscriptions (+ (var-get total-subscriptions) u1))
      (var-set total-active-subscriptions (+ (var-get total-active-subscriptions) u1))
      (var-set total-revenue (+ (var-get total-revenue) payment-amount))
      
      (ok subscription-id)
    )
  )
)

;; Verify user access to service
(define-public (verify-access (user principal) (service-id (string-ascii 50)))
  (let (
    (user-sub (unwrap! (map-get? user-active-subscription user) ERR_NOT_FOUND))
    (subscription-id (get subscription-id user-sub))
    (subscription (unwrap! (map-get? user-subscriptions { subscription-id: subscription-id }) ERR_NOT_FOUND))
    (service (unwrap! (map-get? service-integrations { service-id: service-id }) ERR_NOT_FOUND))
    (permissions (unwrap! (map-get? subscription-permissions { subscription-id: subscription-id }) ERR_NOT_FOUND))
  )
    ;; Check subscription status
    (asserts! (is-eq (get status subscription) STATUS_ACTIVE) ERR_SUBSCRIPTION_EXPIRED)
    (asserts! (< stacks-block-height (get end-date subscription)) ERR_SUBSCRIPTION_EXPIRED)
    (asserts! (>= (get access-level permissions) (get required-plan-level service)) ERR_UNAUTHORIZED)
    (asserts! (get active service) ERR_NOT_FOUND)
    
    ;; Update usage tracking
    (update-subscription-usage subscription-id)
    
    (ok true)
  )
)

;; Cancel user subscription
(define-public (cancel-subscription (subscription-id uint))
  (let (
    (user tx-sender)
    (subscription (unwrap! (map-get? user-subscriptions { subscription-id: subscription-id }) ERR_NOT_FOUND))
  )
    ;; Authorization check
    (asserts! (is-eq user (get user subscription)) ERR_UNAUTHORIZED)
    (asserts! (not (is-eq (get status subscription) STATUS_CANCELLED)) ERR_INVALID_INPUT)
    
    ;; Update subscription status
    (map-set user-subscriptions
      { subscription-id: subscription-id }
      (merge subscription {
        status: STATUS_CANCELLED,
        auto-renew: false,
        last-updated: stacks-block-height,
        cancellation-date: (some stacks-block-height)
      })
    )
    
    ;; Remove active subscription mapping
    (map-delete user-active-subscription user)
    
    ;; Update analytics
    (update-plan-analytics (get plan-id subscription) "CANCEL")
    
    ;; Update global counters
    (var-set total-active-subscriptions (- (var-get total-active-subscriptions) u1))
    
    (ok "Subscription cancelled successfully")
  )
)

;; Upgrade subscription to higher tier
(define-public (upgrade-subscription (subscription-id uint) (new-plan-id uint))
  (let (
    (user tx-sender)
    (current-subscription (unwrap! (map-get? user-subscriptions { subscription-id: subscription-id }) ERR_NOT_FOUND))
    (new-plan (unwrap! (map-get? subscription-plans { plan-id: new-plan-id }) ERR_NOT_FOUND))
    (current-plan (unwrap! (map-get? subscription-plans { plan-id: (get plan-id current-subscription) }) ERR_NOT_FOUND))
  )
    ;; Authorization and validation checks
    (asserts! (is-eq user (get user current-subscription)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status current-subscription) STATUS_ACTIVE) ERR_SUBSCRIPTION_EXPIRED)
    (asserts! (get active new-plan) ERR_PLAN_INACTIVE)
    (asserts! (> (get price new-plan) (get price current-plan)) ERR_INVALID_INPUT)
    
    ;; Update subscription with new plan
    (map-set user-subscriptions
      { subscription-id: subscription-id }
      (merge current-subscription {
        plan-id: new-plan-id,
        payment-amount: (get price new-plan),
        last-updated: stacks-block-height
      })
    )
    
    ;; Update user active subscription mapping
    (map-set user-active-subscription
      user
      { subscription-id: subscription-id, plan-id: new-plan-id }
    )
    
    ;; Update permissions based on new plan
    (map-set subscription-permissions
      { subscription-id: subscription-id }
      {
        features-enabled: (filter-features (get features new-plan)),
        access-level: (get access-level new-plan),
        custom-limits: (list),
        special-permissions: (list)
      }
    )
    
    ;; Update analytics for both plans
    (update-plan-analytics (get plan-id current-subscription) "DOWNGRADE")
    (update-plan-analytics new-plan-id "UPGRADE")
    
    (ok "Subscription upgraded successfully")
  )
)

;; Private helper functions

;; Check if user is admin
(define-private (is-admin (user principal))
  (match (map-get? admins user)
    some-admin (get active some-admin)
    false
  )
)

;; Filter and convert features list
(define-private (filter-features (features (list 10 (string-utf8 100))))
  ;; Convert features to enabled features list
  (list "BASIC_ACCESS" "API_ACCESS" "SUPPORT")
)

;; Update subscription usage
(define-private (update-subscription-usage (subscription-id uint))
  (let (
    (current-period (get-current-period))
    (current-usage (default-to {
      usage-count: u0,
      feature-usage: (list),
      last-access: u0,
      data-consumed: u0,
      api-calls: u0
    } (map-get? subscription-usage { subscription-id: subscription-id, period: current-period })))
  )
    (map-set subscription-usage
      { subscription-id: subscription-id, period: current-period }
      (merge current-usage {
        usage-count: (+ (get usage-count current-usage) u1),
        last-access: stacks-block-height
      })
    )
    true
  )
)

;; Update plan analytics
(define-private (update-plan-analytics (plan-id uint) (action (string-ascii 20)))
  (let (
    (current-analytics (default-to {
      total-subscribers: u0,
      active-subscribers: u0,
      monthly-revenue: u0,
      churn-rate: u0,
      average-lifetime: u0,
      upgrade-rate: u0,
      downgrade-rate: u0
    } (map-get? plan-analytics { plan-id: plan-id })))
  )
    (if (is-eq action "SUBSCRIBE")
        (map-set plan-analytics
          { plan-id: plan-id }
          (merge current-analytics {
            total-subscribers: (+ (get total-subscribers current-analytics) u1),
            active-subscribers: (+ (get active-subscribers current-analytics) u1)
          })
        )
        (if (is-eq action "CANCEL")
            (map-set plan-analytics
              { plan-id: plan-id }
              (merge current-analytics {
                active-subscribers: (- (get active-subscribers current-analytics) u1)
              })
            )
            true
        )
    )
    true
  )
)

;; Get current billing period
(define-private (get-current-period)
  (/ stacks-block-height CYCLE_MONTHLY)
)

;; Read-only functions

;; Get subscription plan details
(define-read-only (get-subscription-plan (plan-id uint))
  (map-get? subscription-plans { plan-id: plan-id })
)

;; Get user subscription details
(define-read-only (get-user-subscription (subscription-id uint))
  (map-get? user-subscriptions { subscription-id: subscription-id })
)

;; Get user's active subscription
(define-read-only (get-user-active-sub (user principal))
  (map-get? user-active-subscription user)
)

;; Get subscription permissions
(define-read-only (get-subscription-permissions (subscription-id uint))
  (map-get? subscription-permissions { subscription-id: subscription-id })
)

;; Get plan analytics
(define-read-only (get-plan-analytics (plan-id uint))
  (map-get? plan-analytics { plan-id: plan-id })
)

;; Get subscription usage for period
(define-read-only (get-subscription-usage (subscription-id uint) (period uint))
  (map-get? subscription-usage { subscription-id: subscription-id, period: period })
)

;; Get system statistics
(define-read-only (get-system-stats)
  {
    total-subscriptions: (var-get total-subscriptions),
    total-active-subscriptions: (var-get total-active-subscriptions),
    total-revenue: (var-get total-revenue),
    total-plans: (var-get plan-id-counter)
  }
)

;; Check if subscription is active
(define-read-only (is-subscription-active (user principal))
  (match (map-get? user-active-subscription user)
    some-sub (
      match (map-get? user-subscriptions { subscription-id: (get subscription-id some-sub) })
        some-subscription (
          and
            (is-eq (get status some-subscription) STATUS_ACTIVE)
            (< stacks-block-height (get end-date some-subscription))
        )
        false
    )
    false
  )
)
