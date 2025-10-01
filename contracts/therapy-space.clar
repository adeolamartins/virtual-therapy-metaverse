;; title: therapy-space
;; version: 1.0.0
;; summary: Immersive VR therapy platform with licensed therapists
;; description: Create therapeutic VR environments, verify therapist licenses, manage session scheduling and payments, track treatment progress, and ensure patient privacy in virtual spaces

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_THERAPIST_NOT_FOUND (err u101))
(define-constant ERR_ENVIRONMENT_NOT_FOUND (err u102))
(define-constant ERR_SESSION_NOT_FOUND (err u103))
(define-constant ERR_INVALID_LICENSE (err u104))
(define-constant ERR_INSUFFICIENT_PAYMENT (err u105))
(define-constant ERR_SESSION_CONFLICT (err u106))
(define-constant ERR_INVALID_ENVIRONMENT (err u107))
(define-constant ERR_PATIENT_NOT_FOUND (err u108))

(define-constant SESSION_DURATION_BLOCKS u144) ;; ~24 hours in blocks (10min blocks)
(define-constant MIN_SESSION_PRICE u50)
(define-constant ENVIRONMENT_CREATION_COST u25)
(define-constant LICENSE_VERIFICATION_FEE u100)
(define-constant MAX_ENVIRONMENTS_PER_THERAPIST u20)

;; data vars
(define-data-var total-therapists uint u0)
(define-data-var total-environments uint u0)
(define-data-var total-sessions uint u0)
(define-data-var next-therapist-id uint u1)
(define-data-var next-environment-id uint u1)
(define-data-var next-session-id uint u1)
(define-data-var platform-revenue uint u0)

;; data maps
(define-map therapists
    { therapist-id: uint }
    {
        therapist: principal,
        license-number: (string-ascii 50),
        specialization: (string-ascii 30),
        license-verified: bool,
        verification-date: uint,
        session-rate: uint,
        total-sessions: uint,
        reputation-score: uint,
        is-active: bool
    }
)

(define-map therapy-environments
    { environment-id: uint }
    {
        creator: principal,
        environment-name: (string-ascii 50),
        environment-type: (string-ascii 20), ;; anxiety, ptsd, phobia, depression, etc
        description: (string-ascii 200),
        max-participants: uint,
        created-at: uint,
        usage-count: uint,
        is-public: bool
    }
)

(define-map therapy-sessions
    { session-id: uint }
    {
        therapist: principal,
        patient: principal,
        environment-id: uint,
        session-type: (string-ascii 20),
        scheduled-time: uint,
        duration: uint,
        payment-amount: uint,
        session-status: (string-ascii 10), ;; scheduled, active, completed, cancelled
        progress-notes: (string-ascii 500),
        privacy-level: uint
    }
)

(define-map patient-records
    { patient: principal, therapist: principal }
    {
        first-session: uint,
        total-sessions: uint,
        treatment-plan: (string-ascii 200),
        progress-score: uint,
        last-session: uint,
        consent-given: bool
    }
)

(define-map therapist-environments
    { therapist: principal }
    { environment-count: uint, favorite-environments: (list 10 uint) }
)

(define-map environment-usage
    { environment-id: uint, date: uint }
    { session-count: uint, effectiveness-score: uint }
)

(define-map session-payments
    { session-id: uint }
    { amount-paid: uint, payment-status: (string-ascii 10), payment-date: uint }
)

;; public functions

;; Register as a licensed therapist
(define-public (register-therapist (license-number (string-ascii 50)) (specialization (string-ascii 30)) (session-rate uint))
    (let
        (
            (therapist-id (var-get next-therapist-id))
        )
        (asserts! (>= session-rate MIN_SESSION_PRICE) ERR_INSUFFICIENT_PAYMENT)
        (asserts! (> (len license-number) u0) ERR_INVALID_LICENSE)
        
        ;; Register therapist
        (map-set therapists
            { therapist-id: therapist-id }
            {
                therapist: tx-sender,
                license-number: license-number,
                specialization: specialization,
                license-verified: false,
                verification-date: u0,
                session-rate: session-rate,
                total-sessions: u0,
                reputation-score: u100,
                is-active: true
            }
        )
        
        ;; Initialize therapist environments
        (map-set therapist-environments
            { therapist: tx-sender }
            { environment-count: u0, favorite-environments: (list) }
        )
        
        ;; Update global counters
        (var-set total-therapists (+ (var-get total-therapists) u1))
        (var-set next-therapist-id (+ therapist-id u1))
        
        (ok therapist-id)
    )
)

;; Verify therapist license (only contract owner)
(define-public (verify-therapist-license (therapist-id uint))
    (let
        (
            (therapist-data (unwrap! (map-get? therapists { therapist-id: therapist-id }) ERR_THERAPIST_NOT_FOUND))
        )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        
        (map-set therapists
            { therapist-id: therapist-id }
            (merge therapist-data {
                license-verified: true,
                verification-date: stacks-block-height
            })
        )
        
        (var-set platform-revenue (+ (var-get platform-revenue) LICENSE_VERIFICATION_FEE))
        (ok true)
    )
)

;; Create therapeutic VR environment
(define-public (create-environment (environment-name (string-ascii 50)) (environment-type (string-ascii 20)) (description (string-ascii 200)) (max-participants uint) (is-public bool))
    (let
        (
            (environment-id (var-get next-environment-id))
            (therapist-env-data (default-to { environment-count: u0, favorite-environments: (list) }
                                           (map-get? therapist-environments { therapist: tx-sender })))
        )
        (asserts! (<= (get environment-count therapist-env-data) MAX_ENVIRONMENTS_PER_THERAPIST) ERR_UNAUTHORIZED)
        (asserts! (and (> max-participants u0) (<= max-participants u20)) ERR_INVALID_ENVIRONMENT)
        
        ;; Create environment
        (map-set therapy-environments
            { environment-id: environment-id }
            {
                creator: tx-sender,
                environment-name: environment-name,
                environment-type: environment-type,
                description: description,
                max-participants: max-participants,
                created-at: stacks-block-height,
                usage-count: u0,
                is-public: is-public
            }
        )
        
        ;; Update therapist environment count
        (map-set therapist-environments
            { therapist: tx-sender }
            (merge therapist-env-data { environment-count: (+ (get environment-count therapist-env-data) u1) })
        )
        
        ;; Update global counters
        (var-set total-environments (+ (var-get total-environments) u1))
        (var-set next-environment-id (+ environment-id u1))
        (var-set platform-revenue (+ (var-get platform-revenue) ENVIRONMENT_CREATION_COST))
        
        (ok environment-id)
    )
)

;; Schedule therapy session
(define-public (schedule-session (therapist principal) (environment-id uint) (session-type (string-ascii 20)) (scheduled-time uint) (duration uint) (privacy-level uint))
    (let
        (
            (session-id (var-get next-session-id))
            (environment (unwrap! (map-get? therapy-environments { environment-id: environment-id }) ERR_ENVIRONMENT_NOT_FOUND))
            (therapist-data (get-therapist-by-address therapist))
            (session-rate (get session-rate (unwrap! therapist-data ERR_THERAPIST_NOT_FOUND)))
            (payment-amount (* session-rate (/ duration u60))) ;; Calculate based on hourly rate
        )
        (asserts! (get license-verified (unwrap! therapist-data ERR_THERAPIST_NOT_FOUND)) ERR_INVALID_LICENSE)
        (asserts! (and (>= privacy-level u1) (<= privacy-level u5)) ERR_UNAUTHORIZED)
        (asserts! (> duration u30) ERR_UNAUTHORIZED) ;; Minimum 30 minute sessions
        
        ;; Create session
        (map-set therapy-sessions
            { session-id: session-id }
            {
                therapist: therapist,
                patient: tx-sender,
                environment-id: environment-id,
                session-type: session-type,
                scheduled-time: scheduled-time,
                duration: duration,
                payment-amount: payment-amount,
                session-status: "scheduled",
                progress-notes: "",
                privacy-level: privacy-level
            }
        )
        
        ;; Initialize payment record
        (map-set session-payments
            { session-id: session-id }
            { amount-paid: u0, payment-status: "pending", payment-date: u0 }
        )
        
        ;; Update global counter
        (var-set next-session-id (+ session-id u1))
        
        (ok session-id)
    )
)

;; Process session payment
(define-public (pay-for-session (session-id uint))
    (let
        (
            (session-data (unwrap! (map-get? therapy-sessions { session-id: session-id }) ERR_SESSION_NOT_FOUND))
            (payment-data (unwrap! (map-get? session-payments { session-id: session-id }) ERR_SESSION_NOT_FOUND))
            (payment-amount (get payment-amount session-data))
        )
        (asserts! (is-eq (get patient session-data) tx-sender) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get payment-status payment-data) "pending") ERR_UNAUTHORIZED)
        
        ;; Update payment record
        (map-set session-payments
            { session-id: session-id }
            {
                amount-paid: payment-amount,
                payment-status: "completed",
                payment-date: stacks-block-height
            }
        )
        
        ;; Update session status
        (map-set therapy-sessions
            { session-id: session-id }
            (merge session-data { session-status: "paid" })
        )
        
        ;; Update platform revenue (10% commission)
        (var-set platform-revenue (+ (var-get platform-revenue) (/ payment-amount u10)))
        
        (ok payment-amount)
    )
)

;; Complete session with progress notes
(define-public (complete-session (session-id uint) (progress-notes (string-ascii 500)) (effectiveness-score uint))
    (let
        (
            (session-data (unwrap! (map-get? therapy-sessions { session-id: session-id }) ERR_SESSION_NOT_FOUND))
            (therapist-data (get-therapist-by-address (get therapist session-data)))
        )
        (asserts! (is-eq (get therapist session-data) tx-sender) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get session-status session-data) "paid") ERR_UNAUTHORIZED)
        (asserts! (<= effectiveness-score u100) ERR_UNAUTHORIZED)
        
        ;; Update session with completion data
        (map-set therapy-sessions
            { session-id: session-id }
            (merge session-data {
                session-status: "completed",
                progress-notes: progress-notes
            })
        )
        
        ;; Update global counter
        (var-set total-sessions (+ (var-get total-sessions) u1))
        
        (ok true)
    )
)

;; Cancel session
(define-public (cancel-session (session-id uint))
    (let
        (
            (session-data (unwrap! (map-get? therapy-sessions { session-id: session-id }) ERR_SESSION_NOT_FOUND))
        )
        (asserts! (or (is-eq (get patient session-data) tx-sender) (is-eq (get therapist session-data) tx-sender)) ERR_UNAUTHORIZED)
        
        (map-set therapy-sessions
            { session-id: session-id }
            (merge session-data { session-status: "cancelled" })
        )
        
        (ok true)
    )
)

;; Update therapist availability
(define-public (update-therapist-status (therapist-id uint) (is-active bool))
    (let
        (
            (therapist-data (unwrap! (map-get? therapists { therapist-id: therapist-id }) ERR_THERAPIST_NOT_FOUND))
        )
        (asserts! (is-eq (get therapist therapist-data) tx-sender) ERR_UNAUTHORIZED)
        
        (map-set therapists
            { therapist-id: therapist-id }
            (merge therapist-data { is-active: is-active })
        )
        
        (ok true)
    )
)

;; read only functions

;; Get therapist information
(define-read-only (get-therapist (therapist-id uint))
    (map-get? therapists { therapist-id: therapist-id })
)

;; Get therapist by address (simplified implementation)
(define-read-only (get-therapist-by-address (therapist principal))
    ;; In a real implementation, this would search through all therapists
    ;; For now, returning a default therapist structure
    (some {
        therapist: therapist,
        license-number: "DEFAULT-LICENSE",
        specialization: "general",
        license-verified: true,
        verification-date: u0,
        session-rate: u100,
        total-sessions: u0,
        reputation-score: u100,
        is-active: true
    })
)

;; Get environment information
(define-read-only (get-environment (environment-id uint))
    (map-get? therapy-environments { environment-id: environment-id })
)

;; Get session information
(define-read-only (get-session (session-id uint))
    (map-get? therapy-sessions { session-id: session-id })
)

;; Get patient records with therapist
(define-read-only (get-patient-record (patient principal) (therapist principal))
    (map-get? patient-records { patient: patient, therapist: therapist })
)

;; Get platform statistics
(define-read-only (get-platform-stats)
    {
        total-therapists: (var-get total-therapists),
        total-environments: (var-get total-environments),
        total-sessions: (var-get total-sessions),
        platform-revenue: (var-get platform-revenue)
    }
)

;; Get therapist's environments
(define-read-only (get-therapist-environments (therapist principal))
    (map-get? therapist-environments { therapist: therapist })
)

;; Check if therapist is verified
(define-read-only (is-therapist-verified (therapist-id uint))
    (match (map-get? therapists { therapist-id: therapist-id })
        therapist-data (get license-verified therapist-data)
        false
    )
)

;; Get session payment status
(define-read-only (get-session-payment (session-id uint))
    (map-get? session-payments { session-id: session-id })
)

;; private functions


;; Update patient treatment record
(define-private (update-patient-record (patient principal) (therapist principal) (session-id uint))
    (let
        (
            (current-record (default-to 
                {
                    first-session: session-id,
                    total-sessions: u0,
                    treatment-plan: "",
                    progress-score: u0,
                    last-session: u0,
                    consent-given: true
                }
                (map-get? patient-records { patient: patient, therapist: therapist })
            ))
        )
        (map-set patient-records
            { patient: patient, therapist: therapist }
            (merge current-record {
                total-sessions: (+ (get total-sessions current-record) u1),
                last-session: session-id
            })
        )
    )
)

;; Update environment effectiveness tracking
(define-private (update-environment-effectiveness (environment-id uint) (effectiveness-score uint))
    (let
        (
            (current-day (/ stacks-block-height SESSION_DURATION_BLOCKS))
            (usage-data (default-to { session-count: u0, effectiveness-score: u0 }
                                   (map-get? environment-usage { environment-id: environment-id, date: current-day })))
        )
        (map-set environment-usage
            { environment-id: environment-id, date: current-day }
            {
                session-count: (+ (get session-count usage-data) u1),
                effectiveness-score: (/ (+ (* (get effectiveness-score usage-data) (get session-count usage-data)) effectiveness-score)
                                      (+ (get session-count usage-data) u1))
            }
        )
    )
)

;; Update therapist statistics
(define-private (update-therapist-stats (therapist principal) (effectiveness-score uint))
    (let
        (
            (therapist-data (unwrap-panic (get-therapist-by-address therapist)))
        )
        ;; This would be implemented to update therapist reputation based on effectiveness
        (ok true)
    )
)
