;; title: social-battery-depletion-predictor
;; version: 1.0.0
;; summary: Machine learning model that forecasts optimal hermit mode activation timing
;; description: This contract monitors social energy levels, predicts optimal interaction timing, and manages hermit mode scheduling

;; traits
;;

;; token definitions
;;

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u401))
(define-constant ERR_INVALID_ENERGY_LEVEL (err u402))
(define-constant ERR_USER_NOT_FOUND (err u403))
(define-constant ERR_INVALID_DURATION (err u404))
(define-constant ERR_HERMIT_MODE_ACTIVE (err u405))
(define-constant ERR_INVALID_INTERACTION_TYPE (err u406))

;; Energy level constants
(define-constant MAX_ENERGY_LEVEL u1000)
(define-constant MIN_ENERGY_LEVEL u0)
(define-constant CRITICAL_ENERGY_THRESHOLD u200)
(define-constant OPTIMAL_ENERGY_THRESHOLD u700)
(define-constant RECHARGE_RATE_PER_BLOCK u2)
(define-constant HERMIT_MODE_MULTIPLIER u5)

;; Interaction types and their energy costs
(define-constant INTERACTION_SMALL_TALK u1)
(define-constant INTERACTION_MEETING u2)
(define-constant INTERACTION_PHONE_CALL u3)
(define-constant INTERACTION_SOCIAL_EVENT u4)
(define-constant INTERACTION_NETWORKING u5)

;; Energy costs for different interaction types
(define-constant SMALL_TALK_COST u50)
(define-constant MEETING_COST u150)
(define-constant PHONE_CALL_COST u100)
(define-constant SOCIAL_EVENT_COST u300)
(define-constant NETWORKING_COST u250)

;; data vars
(define-data-var total-users uint u0)
(define-data-var total-hermit-mode-activations uint u0)
(define-data-var global-average-energy uint u500)
(define-data-var prediction-accuracy-rate uint u850) ;; 85% initial accuracy

;; data maps
(define-map user-energy-profiles principal {
    current-energy: uint,
    max-energy: uint,
    recharge-rate: uint,
    last-update-block: uint,
    hermit-mode-active: bool,
    hermit-mode-end-block: uint,
    total-interactions: uint,
    energy-pattern-score: uint
})

(define-map energy-history principal (list 24 {
    stacks-block-height: uint,
    energy-level: uint,
    interaction-type: uint,
    energy-delta: int
}))

(define-map hermit-mode-sessions principal (list 10 {
    start-block: uint,
    end-block: uint,
    energy-before: uint,
    energy-after: uint,
    effectiveness-rating: uint
}))

(define-map interaction-predictions uint {
    predicted-energy-cost: uint,
    actual-energy-cost: uint,
    interaction-type: uint,
    prediction-accuracy: uint
})

(define-map daily-energy-stats uint {
    date-block: uint,
    average-energy: uint,
    total-interactions: uint,
    hermit-activations: uint,
    energy-variance: uint
})

;; public functions

;; Initialize user energy profile
(define-public (initialize-energy-profile (max-energy uint))
    (let (
        (capped-max-energy (if (> max-energy MAX_ENERGY_LEVEL) MAX_ENERGY_LEVEL max-energy))
    )
        (asserts! (>= max-energy u100) ERR_INVALID_ENERGY_LEVEL)
        
        (map-set user-energy-profiles tx-sender {
            current-energy: capped-max-energy,
            max-energy: capped-max-energy,
            recharge-rate: RECHARGE_RATE_PER_BLOCK,
            last-update-block: stacks-block-height,
            hermit-mode-active: false,
            hermit-mode-end-block: u0,
            total-interactions: u0,
            energy-pattern-score: u500
        })
        
        (var-set total-users (+ (var-get total-users) u1))
        (ok true)
    )
)

;; Record a social interaction and its energy impact
(define-public (record-interaction (interaction-type uint) (duration-minutes uint))
    (let (
        (user-profile (unwrap! (map-get? user-energy-profiles tx-sender) ERR_USER_NOT_FOUND))
        (updated-profile (update-energy-after-time tx-sender))
        (energy-cost (calculate-interaction-cost interaction-type duration-minutes))
        (new-energy (if (>= (get current-energy updated-profile) energy-cost)
                       (- (get current-energy updated-profile) energy-cost)
                       u0))
    )
        (asserts! (and (>= interaction-type u1) (<= interaction-type u5)) ERR_INVALID_INTERACTION_TYPE)
        (asserts! (not (get hermit-mode-active updated-profile)) ERR_HERMIT_MODE_ACTIVE)
        
        ;; Update user profile
        (map-set user-energy-profiles tx-sender (merge updated-profile {
            current-energy: new-energy,
            total-interactions: (+ (get total-interactions updated-profile) u1),
            last-update-block: stacks-block-height
        }))
        
        ;; Add to energy history
        (add-energy-history-entry tx-sender interaction-type (- 0 (to-int energy-cost)))
        
        ;; Check if critical energy level reached
        (if (<= new-energy CRITICAL_ENERGY_THRESHOLD)
            (ok { 
                energy-remaining: new-energy,
                hermit-mode-recommended: true,
                estimated-recharge-time: (calculate-recharge-time new-energy (get max-energy updated-profile))
            })
            (ok {
                energy-remaining: new-energy,
                hermit-mode-recommended: false,
                estimated-recharge-time: u0
            })
        )
    )
)

;; Activate hermit mode for energy conservation
(define-public (activate-hermit-mode (duration-blocks uint))
    (let (
        (user-profile (unwrap! (map-get? user-energy-profiles tx-sender) ERR_USER_NOT_FOUND))
        (updated-profile (update-energy-after-time tx-sender))
        (end-block (+ stacks-block-height duration-blocks))
    )
        (asserts! (> duration-blocks u0) ERR_INVALID_DURATION)
        (asserts! (not (get hermit-mode-active updated-profile)) ERR_HERMIT_MODE_ACTIVE)
        
        (map-set user-energy-profiles tx-sender (merge updated-profile {
            hermit-mode-active: true,
            hermit-mode-end-block: end-block,
            last-update-block: stacks-block-height
        }))
        
        (var-set total-hermit-mode-activations (+ (var-get total-hermit-mode-activations) u1))
        
        (ok {
            hermit-mode-until: end-block,
            current-energy: (get current-energy updated-profile),
            projected-energy-after: (let ((projected (+ (get current-energy updated-profile)
                                                        (* duration-blocks RECHARGE_RATE_PER_BLOCK HERMIT_MODE_MULTIPLIER))))
                                       (if (> projected (get max-energy updated-profile))
                                           (get max-energy updated-profile)
                                           projected))
        })
    )
)

;; Deactivate hermit mode manually
(define-public (deactivate-hermit-mode)
    (let (
        (user-profile (unwrap! (map-get? user-energy-profiles tx-sender) ERR_USER_NOT_FOUND))
        (updated-profile (update-energy-after-time tx-sender))
    )
        (asserts! (get hermit-mode-active updated-profile) ERR_INVALID_DURATION)
        
        ;; Record hermit mode session
        (add-hermit-session tx-sender 
                           (- stacks-block-height (- (get hermit-mode-end-block updated-profile) stacks-block-height))
                           stacks-block-height
                           (get current-energy user-profile)
                           (get current-energy updated-profile))
        
        (map-set user-energy-profiles tx-sender (merge updated-profile {
            hermit-mode-active: false,
            hermit-mode-end-block: u0
        }))
        
        (ok (get current-energy updated-profile))
    )
)

;; Manually recharge energy (for meditation, nature time, etc.)
(define-public (manual-energy-recharge (recharge-amount uint))
    (let (
        (user-profile (unwrap! (map-get? user-energy-profiles tx-sender) ERR_USER_NOT_FOUND))
        (updated-profile (update-energy-after-time tx-sender))
        (new-energy (let ((recharged (+ (get current-energy updated-profile) recharge-amount)))
                       (if (> recharged (get max-energy updated-profile))
                           (get max-energy updated-profile)
                           recharged)))
    )
        (asserts! (and (> recharge-amount u0) (<= recharge-amount u500)) ERR_INVALID_ENERGY_LEVEL)
        
        (map-set user-energy-profiles tx-sender (merge updated-profile {
            current-energy: new-energy,
            last-update-block: stacks-block-height
        }))
        
        ;; Add positive energy history entry
        (add-energy-history-entry tx-sender u0 (to-int recharge-amount))
        
        (ok new-energy)
    )
)

;; Predict optimal interaction timing
(define-public (get-interaction-recommendation (interaction-type uint) (duration-minutes uint))
    (let (
        (user-profile (unwrap! (map-get? user-energy-profiles tx-sender) ERR_USER_NOT_FOUND))
        (updated-profile (update-energy-after-time tx-sender))
        (predicted-cost (calculate-interaction-cost interaction-type duration-minutes))
        (current-energy (get current-energy updated-profile))
    )
        (asserts! (and (>= interaction-type u1) (<= interaction-type u5)) ERR_INVALID_INTERACTION_TYPE)
        
        (ok {
            current-energy: current-energy,
            predicted-cost: predicted-cost,
            energy-after: (if (>= current-energy predicted-cost) (- current-energy predicted-cost) u0),
            recommendation: (if (>= current-energy (+ predicted-cost u100))
                              "optimal"
                              (if (>= current-energy predicted-cost)
                                "caution"
                                "avoid")),
            suggested-delay-blocks: (if (< current-energy predicted-cost)
                                      (calculate-recharge-time current-energy predicted-cost)
                                      u0)
        })
    )
)

;; read only functions

;; Get current user energy profile
(define-read-only (get-energy-profile (user principal))
    (match (map-get? user-energy-profiles user)
        profile (ok (update-energy-calculation profile stacks-block-height))
        ERR_USER_NOT_FOUND
    )
)

;; Get user's energy history
(define-read-only (get-energy-history (user principal))
    (default-to (list) (map-get? energy-history user))
)

;; Get system-wide energy statistics
(define-read-only (get-system-energy-stats)
    {
        total-users: (var-get total-users),
        total-hermit-activations: (var-get total-hermit-mode-activations),
        global-average-energy: (var-get global-average-energy),
        prediction-accuracy: (var-get prediction-accuracy-rate)
    }
)

;; Check if hermit mode is recommended for user
(define-read-only (is-hermit-mode-recommended (user principal))
    (match (map-get? user-energy-profiles user)
        profile (let (
                    (updated-profile (update-energy-calculation profile stacks-block-height))
                )
                    (<= (get current-energy updated-profile) CRITICAL_ENERGY_THRESHOLD)
                )
        false
    )
)

;; Get user's hermit mode history
(define-read-only (get-hermit-mode-history (user principal))
    (default-to (list) (map-get? hermit-mode-sessions user))
)

;; Calculate energy efficiency score for user
(define-read-only (calculate-energy-efficiency (user principal))
    (match (map-get? user-energy-profiles user)
        profile (let (
                    (total-interactions (get total-interactions profile))
                    (pattern-score (get energy-pattern-score profile))
                )
                    (if (> total-interactions u0)
                        (/ (* pattern-score u100) total-interactions)
                        u0)
                )
        u0
    )
)

;; Get daily energy statistics
(define-read-only (get-daily-stats (date-block uint))
    (map-get? daily-energy-stats date-block)
)

;; private functions

;; Update energy after time passage
(define-private (update-energy-after-time (user principal))
    (let (
        (profile (unwrap-panic (map-get? user-energy-profiles user)))
        (updated-profile (update-energy-calculation profile stacks-block-height))
    )
        (map-set user-energy-profiles user updated-profile)
        updated-profile
    )
)

;; Calculate energy after time passage
(define-private (update-energy-calculation (profile (tuple (current-energy uint) (max-energy uint) (recharge-rate uint) (last-update-block uint) (hermit-mode-active bool) (hermit-mode-end-block uint) (total-interactions uint) (energy-pattern-score uint))) (current-block uint))
    (let (
        (blocks-passed (- current-block (get last-update-block profile)))
        (recharge-multiplier (if (get hermit-mode-active profile) HERMIT_MODE_MULTIPLIER u1))
        (energy-gain (* blocks-passed (get recharge-rate profile) recharge-multiplier))
        (new-energy (let ((recharged (+ (get current-energy profile) energy-gain)))
                       (if (> recharged (get max-energy profile))
                           (get max-energy profile)
                           recharged)))
        (hermit-still-active (and (get hermit-mode-active profile) 
                                 (< current-block (get hermit-mode-end-block profile))))
    )
        (merge profile {
            current-energy: new-energy,
            last-update-block: current-block,
            hermit-mode-active: hermit-still-active,
            hermit-mode-end-block: (if hermit-still-active (get hermit-mode-end-block profile) u0)
        })
    )
)

;; Calculate interaction energy cost based on type and duration
(define-private (calculate-interaction-cost (interaction-type uint) (duration-minutes uint))
    (let (
        (base-cost (if (is-eq interaction-type u1) SMALL_TALK_COST
                    (if (is-eq interaction-type u2) MEETING_COST
                    (if (is-eq interaction-type u3) PHONE_CALL_COST
                    (if (is-eq interaction-type u4) SOCIAL_EVENT_COST
                    (if (is-eq interaction-type u5) NETWORKING_COST
                        u50)))))) ;; default cost
        (duration-multiplier (if (> duration-minutes u60) u2 u1))
    )
        (* base-cost duration-multiplier)
    )
)

;; Calculate time needed to recharge to target energy
(define-private (calculate-recharge-time (current-energy uint) (target-energy uint))
    (if (>= current-energy target-energy)
        u0
        (/ (- target-energy current-energy) RECHARGE_RATE_PER_BLOCK)
    )
)

;; Add entry to user's energy history
(define-private (add-energy-history-entry (user principal) (interaction-type uint) (energy-delta int))
    (let (
        (current-history (default-to (list) (map-get? energy-history user)))
        (new-entry {
            stacks-block-height: stacks-block-height,
            energy-level: (get current-energy (unwrap-panic (map-get? user-energy-profiles user))),
            interaction-type: interaction-type,
            energy-delta: energy-delta
        })
        (updated-history (unwrap-panic (as-max-len? (append current-history new-entry) u24)))
    )
        (map-set energy-history user updated-history)
        true
    )
)

;; Add hermit mode session to history
(define-private (add-hermit-session (user principal) (start-block uint) (end-block uint) (energy-before uint) (energy-after uint))
    (let (
        (current-sessions (default-to (list) (map-get? hermit-mode-sessions user)))
        (new-session {
            start-block: start-block,
            end-block: end-block,
            energy-before: energy-before,
            energy-after: energy-after,
            effectiveness-rating: (if (> energy-after energy-before)
                                    (/ (* (- energy-after energy-before) u100) energy-before)
                                    u0)
        })
        (updated-sessions (unwrap-panic (as-max-len? (append current-sessions new-session) u10)))
    )
        (map-set hermit-mode-sessions user updated-sessions)
        true
    )
)

