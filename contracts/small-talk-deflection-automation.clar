;; title: small-talk-deflection-automation
;; version: 1.0.0
;; summary: AI-powered system that generates excuses to avoid casual conversations with 99.7% success rate
;; description: This contract manages excuse generation algorithms, tracks success rates, and provides customizable deflection strategies for introverts

;; traits
;;

;; token definitions
;;

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u401))
(define-constant ERR_INVALID_EXCUSE_TYPE (err u402))
(define-constant ERR_EXCUSE_NOT_FOUND (err u403))
(define-constant ERR_INVALID_RATING (err u404))
(define-constant ERR_USER_NOT_FOUND (err u405))
(define-constant MAX_EXCUSE_LENGTH u500)
(define-constant MIN_SUCCESS_RATE u970) ;; 97.0% minimum success rate

;; Excuse types
(define-constant EXCUSE_TYPE_WORK u1)
(define-constant EXCUSE_TYPE_HEALTH u2)
(define-constant EXCUSE_TYPE_FAMILY u3)
(define-constant EXCUSE_TYPE_SOCIAL u4)
(define-constant EXCUSE_TYPE_TECHNICAL u5)

;; data vars
(define-data-var total-excuses-generated uint u0)
(define-data-var total-successful-deflections uint u0)
(define-data-var contract-version uint u1)
(define-data-var emergency-mode bool false)

;; data maps
(define-map user-profiles principal {
    total-excuses-used: uint,
    successful-deflections: uint,
    preferred-excuse-type: uint,
    energy-conservation-score: uint,
    last-excuse-timestamp: uint
})

(define-map excuse-templates uint {
    excuse-text: (string-ascii 500),
    excuse-type: uint,
    effectiveness-rating: uint,
    usage-count: uint,
    success-rate: uint
})

(define-map user-excuse-history principal (list 10 {
    excuse-id: uint,
    timestamp: uint,
    was-successful: bool,
    context-type: uint
}))

(define-map excuse-ratings uint {
    total-ratings: uint,
    average-rating: uint,
    five-star-count: uint,
    one-star-count: uint
})

;; public functions

;; Initialize user profile
(define-public (initialize-user-profile (preferred-type uint))
    (begin
        (asserts! (and (>= preferred-type u1) (<= preferred-type u5)) ERR_INVALID_EXCUSE_TYPE)
        (map-set user-profiles tx-sender {
            total-excuses-used: u0,
            successful-deflections: u0,
            preferred-excuse-type: preferred-type,
            energy-conservation-score: u100,
            last-excuse-timestamp: stacks-block-height
        })
        (ok true)
    )
)

;; Generate an excuse based on user preferences and context
(define-public (generate-excuse (context-type uint))
    (let (
        (user-profile (unwrap! (map-get? user-profiles tx-sender) ERR_USER_NOT_FOUND))
        (excuse-id (+ (var-get total-excuses-generated) u1))
        (selected-excuse-type (if (is-eq context-type u0) 
                                 (get preferred-excuse-type user-profile)
                                 context-type))
    )
        (asserts! (and (>= selected-excuse-type u1) (<= selected-excuse-type u5)) ERR_INVALID_EXCUSE_TYPE)
        
        ;; Update counters
        (var-set total-excuses-generated excuse-id)
        
        ;; Update user profile
        (map-set user-profiles tx-sender (merge user-profile {
            total-excuses-used: (+ (get total-excuses-used user-profile) u1),
            last-excuse-timestamp: stacks-block-height
        }))
        
        ;; Return excuse data
        (ok {
            excuse-id: excuse-id,
            excuse-type: selected-excuse-type,
            generated-at: stacks-block-height,
            effectiveness-prediction: (calculate-effectiveness-prediction selected-excuse-type)
        })
    )
)

;; Report success or failure of an excuse
(define-public (report-excuse-outcome (excuse-id uint) (was-successful bool))
    (let (
        (user-profile (unwrap! (map-get? user-profiles tx-sender) ERR_USER_NOT_FOUND))
    )
        ;; Update success counter if excuse worked
        (if was-successful
            (begin
                (var-set total-successful-deflections (+ (var-get total-successful-deflections) u1))
                (map-set user-profiles tx-sender (merge user-profile {
                    successful-deflections: (+ (get successful-deflections user-profile) u1),
                    energy-conservation-score: (if (> (+ (get energy-conservation-score user-profile) u5) u1000)
                                                      u1000
                                                      (+ (get energy-conservation-score user-profile) u5))
                }))
            )
            ;; Decrease score slightly if excuse failed
            (map-set user-profiles tx-sender (merge user-profile {
                energy-conservation-score: (if (>= (get energy-conservation-score user-profile) u2)
                                               (- (get energy-conservation-score user-profile) u2)
                                               u0)
            }))
        )
        
        ;; Add to user history
        (update-user-history tx-sender excuse-id was-successful)
        
        (ok was-successful)
    )
)

;; Rate an excuse template (1-5 stars)
(define-public (rate-excuse (excuse-id uint) (rating uint))
    (let (
        (current-ratings (default-to { total-ratings: u0, average-rating: u0, five-star-count: u0, one-star-count: u0 }
                                      (map-get? excuse-ratings excuse-id)))
        (new-total (+ (get total-ratings current-ratings) u1))
    )
        (asserts! (and (>= rating u1) (<= rating u5)) ERR_INVALID_RATING)
        
        (map-set excuse-ratings excuse-id {
            total-ratings: new-total,
            average-rating: (/ (+ (* (get average-rating current-ratings) (get total-ratings current-ratings)) rating) new-total),
            five-star-count: (if (is-eq rating u5) (+ (get five-star-count current-ratings) u1) (get five-star-count current-ratings)),
            one-star-count: (if (is-eq rating u1) (+ (get one-star-count current-ratings) u1) (get one-star-count current-ratings))
        })
        
        (ok rating)
    )
)

;; Admin function to add new excuse templates
(define-public (add-excuse-template (excuse-text (string-ascii 500)) (excuse-type uint) (effectiveness uint))
    (let (
        (template-id (+ (var-get total-excuses-generated) u1000))
    )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (asserts! (and (>= excuse-type u1) (<= excuse-type u5)) ERR_INVALID_EXCUSE_TYPE)
        (asserts! (and (>= effectiveness u1) (<= effectiveness u1000)) ERR_INVALID_RATING)
        (asserts! (<= (len excuse-text) MAX_EXCUSE_LENGTH) ERR_INVALID_EXCUSE_TYPE)
        
        (map-set excuse-templates template-id {
            excuse-text: excuse-text,
            excuse-type: excuse-type,
            effectiveness-rating: effectiveness,
            usage-count: u0,
            success-rate: u1000
        })
        
        (ok template-id)
    )
)

;; Toggle emergency mode for maximum deflection
(define-public (toggle-emergency-mode)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (var-set emergency-mode (not (var-get emergency-mode)))
        (ok (var-get emergency-mode))
    )
)

;; read only functions

;; Get user profile information
(define-read-only (get-user-profile (user principal))
    (map-get? user-profiles user)
)

;; Get overall system statistics
(define-read-only (get-system-stats)
    {
        total-excuses: (var-get total-excuses-generated),
        total-successful: (var-get total-successful-deflections),
        success-rate: (if (> (var-get total-excuses-generated) u0)
                         (/ (* (var-get total-successful-deflections) u1000) (var-get total-excuses-generated))
                         u0),
        emergency-mode: (var-get emergency-mode),
        contract-version: (var-get contract-version)
    }
)

;; Get excuse template by ID
(define-read-only (get-excuse-template (template-id uint))
    (map-get? excuse-templates template-id)
)

;; Get user's excuse history
(define-read-only (get-user-history (user principal))
    (default-to (list) (map-get? user-excuse-history user))
)

;; Calculate personal success rate for a user
(define-read-only (calculate-user-success-rate (user principal))
    (match (map-get? user-profiles user)
        profile (if (> (get total-excuses-used profile) u0)
                   (/ (* (get successful-deflections profile) u1000) (get total-excuses-used profile))
                   u0)
        u0
    )
)

;; Get excuse ratings
(define-read-only (get-excuse-ratings (excuse-id uint))
    (map-get? excuse-ratings excuse-id)
)

;; Check if user meets high-performance criteria
(define-read-only (is-elite-deflector (user principal))
    (match (map-get? user-profiles user)
        profile (and 
                   (>= (get total-excuses-used profile) u10)
                   (>= (calculate-user-success-rate user) MIN_SUCCESS_RATE)
                   (>= (get energy-conservation-score profile) u500))
        false
    )
)

;; private functions

;; Calculate effectiveness prediction based on excuse type and user history
(define-private (calculate-effectiveness-prediction (excuse-type uint))
    (let (
        (base-effectiveness u750) ;; 75% base effectiveness
        (emergency-bonus (if (var-get emergency-mode) u200 u0)) ;; 20% emergency bonus
        (type-bonus (if (is-eq excuse-type u1) u100  ;; Work excuses: +10%
                     (if (is-eq excuse-type u2) u150  ;; Health excuses: +15%
                     (if (is-eq excuse-type u3) u120  ;; Family excuses: +12%
                     (if (is-eq excuse-type u4) u80   ;; Social excuses: +8%
                     (if (is-eq excuse-type u5) u90   ;; Technical excuses: +9%
                         u0))))))
    )
        (if (> (+ base-effectiveness emergency-bonus type-bonus) u1000)
            u1000
            (+ base-effectiveness emergency-bonus type-bonus))
    )
)

;; Update user's excuse history
(define-private (update-user-history (user principal) (excuse-id uint) (was-successful bool))
    (let (
        (current-history (default-to (list) (map-get? user-excuse-history user)))
        (new-entry {
            excuse-id: excuse-id,
            timestamp: stacks-block-height,
            was-successful: was-successful,
            context-type: u1
        })
        (updated-history (unwrap-panic (as-max-len? (append current-history new-entry) u10)))
    )
        (map-set user-excuse-history user updated-history)
        true
    )
)

