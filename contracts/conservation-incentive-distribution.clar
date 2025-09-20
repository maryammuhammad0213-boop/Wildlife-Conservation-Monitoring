;; Conservation Incentive Distribution Contract
;; Automated payments to local communities for verified conservation activities

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_PARTICIPANT_NOT_FOUND (err u404))
(define-constant ERR_INVALID_DATA (err u400))
(define-constant ERR_INSUFFICIENT_FUNDS (err u402))
(define-constant ERR_ACTIVITY_NOT_FOUND (err u404))
(define-constant ERR_ALREADY_REWARDED (err u409))
(define-constant ERR_INVALID_ACTIVITY (err u422))

;; Token amounts (in microSTX)
(define-constant BASE_REWARD_AMOUNT u1000000) ;; 1 STX
(define-constant MULTIPLIER_HABITAT_PROTECTION u2)
(define-constant MULTIPLIER_WILDLIFE_MONITORING u15)
(define-constant MULTIPLIER_COMMUNITY_EDUCATION u1)
(define-constant MULTIPLIER_ANTI_POACHING u3)

;; Data Variables
(define-data-var participant-counter uint u0)
(define-data-var activity-counter uint u0)
(define-data-var total-rewards-distributed uint u0)
(define-data-var total-conservation-fund uint u0)
(define-data-var verification-threshold uint u3)

;; Data Maps
(define-map conservation-participants
    { participant-id: uint }
    {
        participant-address: principal,
        name: (string-ascii 50),
        location: (string-ascii 30),
        registration-date: uint,
        total-activities: uint,
        total-rewards-earned: uint,
        reputation-score: uint,
        active-status: bool,
        community-role: (string-ascii 20)
    }
)

(define-map conservation-activities
    { activity-id: uint }
    {
        participant-id: uint,
        activity-type: (string-ascii 25),
        description: (string-ascii 100),
        evidence-hash: (string-ascii 64),
        location: (string-ascii 30),
        duration-hours: uint,
        impact-score: uint,
        submission-date: uint,
        verification-status: (string-ascii 15),
        verifications-received: uint,
        reward-amount: uint,
        reward-distributed: bool
    }
)

(define-map activity-verifications
    { activity-id: uint, verifier: principal }
    {
        verified: bool,
        verification-date: uint,
        verification-notes: (string-ascii 100),
        verifier-reputation: uint
    }
)

(define-map authorized-verifiers
    { verifier: principal }
    {
        authorized: bool,
        specialization: (string-ascii 25),
        verification-count: uint,
        accuracy-rating: uint,
        registration-date: uint
    }
)

(define-map community-impact-metrics
    { region: (string-ascii 20), month: uint }
    {
        participants-active: uint,
        total-activities: uint,
        habitat-protected-hectares: uint,
        wildlife-monitored-count: uint,
        education-sessions-conducted: uint,
        poaching-incidents-prevented: uint
    }
)

(define-map reward-distribution-history
    { participant-id: uint, month: uint }
    {
        activities-completed: uint,
        total-rewards: uint,
        bonus-multiplier: uint,
        consistency-bonus: uint,
        final-amount: uint
    }
)

;; Authorization Functions
(define-private (is-authorized-verifier (caller principal))
    (or 
        (is-eq caller CONTRACT_OWNER)
        (default-to false (get authorized (map-get? authorized-verifiers { verifier: caller })))
    )
)

(define-private (is-contract-owner (caller principal))
    (is-eq caller CONTRACT_OWNER)
)

;; Participant Management Functions
(define-public (register-conservation-participant
    (participant-address principal)
    (name (string-ascii 50))
    (location (string-ascii 30))
    (community-role (string-ascii 20))
)
    (begin
        (asserts! (or (is-contract-owner tx-sender) (is-authorized-verifier tx-sender)) ERR_UNAUTHORIZED)
        
        (let ((new-participant-id (+ (var-get participant-counter) u1)))
            (map-set conservation-participants
                { participant-id: new-participant-id }
                {
                    participant-address: participant-address,
                    name: name,
                    location: location,
                    registration-date: stacks-block-height,
                    total-activities: u0,
                    total-rewards-earned: u0,
                    reputation-score: u50,
                    active-status: true,
                    community-role: community-role
                }
            )
            (var-set participant-counter new-participant-id)
            (ok new-participant-id)
        )
    )
)

(define-public (update-participant-status (participant-id uint) (active bool))
    (begin
        (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
        (let ((participant-info (unwrap! (map-get? conservation-participants { participant-id: participant-id }) ERR_PARTICIPANT_NOT_FOUND)))
            (map-set conservation-participants
                { participant-id: participant-id }
                (merge participant-info { active-status: active })
            )
            (ok true)
        )
    )
)

;; Activity Submission Functions
(define-public (submit-conservation-activity
    (participant-id uint)
    (activity-type (string-ascii 25))
    (description (string-ascii 100))
    (evidence-hash (string-ascii 64))
    (location (string-ascii 30))
    (duration-hours uint)
    (estimated-impact uint)
)
    (begin
        (let ((participant-info (unwrap! (map-get? conservation-participants { participant-id: participant-id }) ERR_PARTICIPANT_NOT_FOUND)))
            (asserts! (get active-status participant-info) ERR_INVALID_DATA)
            (asserts! (> duration-hours u0) ERR_INVALID_DATA)
            (asserts! (<= estimated-impact u100) ERR_INVALID_DATA)
            
            (let ((new-activity-id (+ (var-get activity-counter) u1))
                  (calculated-reward (calculate-reward-amount activity-type duration-hours estimated-impact)))
                
                (map-set conservation-activities
                    { activity-id: new-activity-id }
                    {
                        participant-id: participant-id,
                        activity-type: activity-type,
                        description: description,
                        evidence-hash: evidence-hash,
                        location: location,
                        duration-hours: duration-hours,
                        impact-score: estimated-impact,
                        submission-date: stacks-block-height,
                        verification-status: "pending",
                        verifications-received: u0,
                        reward-amount: calculated-reward,
                        reward-distributed: false
                    }
                )
                
                (var-set activity-counter new-activity-id)
                (ok new-activity-id)
            )
        )
    )
)

;; Verification Functions
(define-public (verify-conservation-activity
    (activity-id uint)
    (verified bool)
    (verification-notes (string-ascii 100))
)
    (begin
        (asserts! (is-authorized-verifier tx-sender) ERR_UNAUTHORIZED)
        (let ((activity-info (unwrap! (map-get? conservation-activities { activity-id: activity-id }) ERR_ACTIVITY_NOT_FOUND))
              (verifier-info (unwrap! (map-get? authorized-verifiers { verifier: tx-sender }) ERR_UNAUTHORIZED)))
            
            ;; Record verification
            (map-set activity-verifications
                { activity-id: activity-id, verifier: tx-sender }
                {
                    verified: verified,
                    verification-date: stacks-block-height,
                    verification-notes: verification-notes,
                    verifier-reputation: (get accuracy-rating verifier-info)
                }
            )
            
            ;; Update activity verification count
            (let ((new-verification-count (+ (get verifications-received activity-info) u1)))
                (map-set conservation-activities
                    { activity-id: activity-id }
                    (merge activity-info { 
                        verifications-received: new-verification-count,
                        verification-status: (if (and verified (>= new-verification-count (var-get verification-threshold))) "verified" "pending")
                    })
                )
                
                ;; Update verifier stats
                (map-set authorized-verifiers
                    { verifier: tx-sender }
                    (merge verifier-info { verification-count: (+ (get verification-count verifier-info) u1) })
                )
                
                ;; Auto-distribute reward if threshold met
                (if (and verified (>= new-verification-count (var-get verification-threshold)))
                    (try! (distribute-reward activity-id))
                    true
                )
                
                (ok true)
            )
        )
    )
)

;; Reward Distribution Functions
(define-public (distribute-reward (activity-id uint))
    (begin
        (let ((activity-info (unwrap! (map-get? conservation-activities { activity-id: activity-id }) ERR_ACTIVITY_NOT_FOUND))
              (participant-info (unwrap! (map-get? conservation-participants { participant-id: (get participant-id activity-info) }) ERR_PARTICIPANT_NOT_FOUND)))
            
            (asserts! (is-eq (get verification-status activity-info) "verified") ERR_INVALID_ACTIVITY)
            (asserts! (not (get reward-distributed activity-info)) ERR_ALREADY_REWARDED)
            (asserts! (>= (var-get total-conservation-fund) (get reward-amount activity-info)) ERR_INSUFFICIENT_FUNDS)
            
            ;; Transfer reward
            (try! (stx-transfer? (get reward-amount activity-info) (as-contract tx-sender) (get participant-address participant-info)))
            
            ;; Update activity status
            (map-set conservation-activities
                { activity-id: activity-id }
                (merge activity-info { reward-distributed: true })
            )
            
            ;; Update participant stats
            (map-set conservation-participants
                { participant-id: (get participant-id activity-info) }
                (merge participant-info {
                    total-activities: (+ (get total-activities participant-info) u1),
                    total-rewards-earned: (+ (get total-rewards-earned participant-info) (get reward-amount activity-info)),
                    reputation-score: (if (>= (+ (get reputation-score participant-info) u5) u100) u100 (+ (get reputation-score participant-info) u5))
                })
            )
            
            ;; Update global stats
            (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) (get reward-amount activity-info)))
            (var-set total-conservation-fund (- (var-get total-conservation-fund) (get reward-amount activity-info)))
            
            (ok true)
        )
    )
)

;; Fund Management Functions
(define-public (fund-conservation-program (amount uint))
    (begin
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        (var-set total-conservation-fund (+ (var-get total-conservation-fund) amount))
        (ok true)
    )
)

;; Verifier Management Functions
(define-public (authorize-verifier
    (verifier principal)
    (specialization (string-ascii 25))
)
    (begin
        (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
        (map-set authorized-verifiers
            { verifier: verifier }
            {
                authorized: true,
                specialization: specialization,
                verification-count: u0,
                accuracy-rating: u80,
                registration-date: stacks-block-height
            }
        )
        (ok true)
    )
)

(define-public (revoke-verifier (verifier principal))
    (begin
        (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
        (let ((verifier-info (unwrap! (map-get? authorized-verifiers { verifier: verifier }) ERR_PARTICIPANT_NOT_FOUND)))
            (map-set authorized-verifiers
                { verifier: verifier }
                (merge verifier-info { authorized: false })
            )
            (ok true)
        )
    )
)

;; Helper Functions
(define-private (calculate-reward-amount (activity-type (string-ascii 25)) (duration uint) (impact uint))
    (let ((base-amount BASE_REWARD_AMOUNT)
          (duration-factor (/ (* duration u100) u8))
          (impact-factor (/ (* impact u100) u50))
          (type-multiplier (get-activity-multiplier activity-type)))
        
        (/ (* (* (* base-amount type-multiplier) duration-factor) impact-factor) u10000)
    )
)

(define-private (get-activity-multiplier (activity-type (string-ascii 25)))
    (if (is-eq activity-type "habitat-protection")
        MULTIPLIER_HABITAT_PROTECTION
        (if (is-eq activity-type "wildlife-monitoring")
            MULTIPLIER_WILDLIFE_MONITORING
            (if (is-eq activity-type "community-education")
                MULTIPLIER_COMMUNITY_EDUCATION
                (if (is-eq activity-type "anti-poaching")
                    MULTIPLIER_ANTI_POACHING
                    u1
                )
            )
        )
    )
)

;; Read-only Functions
(define-read-only (get-participant-info (participant-id uint))
    (map-get? conservation-participants { participant-id: participant-id })
)

(define-read-only (get-activity-info (activity-id uint))
    (map-get? conservation-activities { activity-id: activity-id })
)

(define-read-only (get-activity-verification (activity-id uint) (verifier principal))
    (map-get? activity-verifications { activity-id: activity-id, verifier: verifier })
)

(define-read-only (get-verifier-info (verifier principal))
    (map-get? authorized-verifiers { verifier: verifier })
)

(define-read-only (get-participant-count)
    (var-get participant-counter)
)

(define-read-only (get-activity-count)
    (var-get activity-counter)
)

(define-read-only (get-total-rewards-distributed)
    (var-get total-rewards-distributed)
)

(define-read-only (get-conservation-fund-balance)
    (var-get total-conservation-fund)
)

(define-read-only (get-verification-threshold)
    (var-get verification-threshold)
)

(define-read-only (is-verifier-authorized (verifier principal))
    (default-to false (get authorized (map-get? authorized-verifiers { verifier: verifier })))
)

(define-read-only (calculate-potential-reward (activity-type (string-ascii 25)) (duration uint) (impact uint))
    (calculate-reward-amount activity-type duration impact)
)

(define-read-only (get-contract-owner)
    CONTRACT_OWNER
)

;; title: conservation-incentive-distribution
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

