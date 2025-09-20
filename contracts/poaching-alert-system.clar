;; Poaching Alert System Contract
;; Automated poaching detection with immediate ranger deployment and law enforcement alerts

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_ALERT_NOT_FOUND (err u404))
(define-constant ERR_INVALID_DATA (err u400))
(define-constant ERR_ALREADY_RESOLVED (err u409))
(define-constant ERR_INVALID_COORDINATES (err u422))
(define-constant ERR_INVALID_THREAT_LEVEL (err u423))

;; Data Variables
(define-data-var alert-counter uint u0)
(define-data-var response-counter uint u0)
(define-data-var total-incidents uint u0)
(define-data-var active-alerts uint u0)

;; Data Maps
(define-map threat-alerts
    { alert-id: uint }
    {
        threat-type: (string-ascii 20),
        threat-level: uint,
        location: { latitude: int, longitude: int },
        detected-at: uint,
        status: (string-ascii 15),
        evidence-hash: (string-ascii 64),
        detection-method: (string-ascii 25),
        reported-by: principal,
        priority-score: uint
    }
)

(define-map ranger-responses
    { response-id: uint }
    {
        alert-id: uint,
        ranger-id: (string-ascii 20),
        deployment-time: uint,
        arrival-time: (optional uint),
        response-status: (string-ascii 15),
        action-taken: (string-ascii 50),
        outcome: (string-ascii 30),
        evidence-collected: bool,
        responder: principal
    }
)

(define-map law-enforcement-alerts
    { alert-id: uint }
    {
        agency: (string-ascii 30),
        notification-time: uint,
        acknowledged: bool,
        case-number: (optional (string-ascii 20)),
        severity: uint,
        follow-up-required: bool
    }
)

(define-map authorized-reporters
    { reporter: principal }
    {
        authorized: bool,
        clearance-level: uint,
        registration-date: uint,
        reports-submitted: uint
    }
)

(define-map incident-statistics
    { region: (string-ascii 20), month: uint }
    {
        total-alerts: uint,
        resolved-cases: uint,
        prevention-rate: uint,
        average-response-time: uint
    }
)

;; Authorization Functions
(define-private (is-authorized-reporter (caller principal))
    (or 
        (is-eq caller CONTRACT_OWNER)
        (default-to false (get authorized (map-get? authorized-reporters { reporter: caller })))
    )
)

(define-private (is-contract-owner (caller principal))
    (is-eq caller CONTRACT_OWNER)
)

(define-private (has-sufficient-clearance (caller principal) (required-level uint))
    (>= (default-to u0 (get clearance-level (map-get? authorized-reporters { reporter: caller }))) required-level)
)

;; Alert Management Functions
(define-public (submit-threat-alert
    (threat-type (string-ascii 20))
    (threat-level uint)
    (latitude int)
    (longitude int)
    (evidence-hash (string-ascii 64))
    (detection-method (string-ascii 25))
)
    (begin
        (asserts! (is-authorized-reporter tx-sender) ERR_UNAUTHORIZED)
        (asserts! (and (>= threat-level u1) (<= threat-level u5)) ERR_INVALID_THREAT_LEVEL)
        (asserts! (and (>= latitude -900000) (<= latitude 900000)) ERR_INVALID_COORDINATES)
        (asserts! (and (>= longitude -1800000) (<= longitude 1800000)) ERR_INVALID_COORDINATES)
        
        (let ((new-alert-id (+ (var-get alert-counter) u1))
              (priority-score (calculate-priority-score threat-level)))
            
            (map-set threat-alerts
                { alert-id: new-alert-id }
                {
                    threat-type: threat-type,
                    threat-level: threat-level,
                    location: { latitude: latitude, longitude: longitude },
                    detected-at: stacks-block-height,
                    status: "active",
                    evidence-hash: evidence-hash,
                    detection-method: detection-method,
                    reported-by: tx-sender,
                    priority-score: priority-score
                }
            )
            
            (var-set alert-counter new-alert-id)
            (var-set active-alerts (+ (var-get active-alerts) u1))
            (var-set total-incidents (+ (var-get total-incidents) u1))
            
            ;; Auto-notify law enforcement for high priority threats
            (if (>= threat-level u4)
                (try! (notify-law-enforcement new-alert-id "Wildlife Authority" threat-level))
                true
            )
            
            (ok new-alert-id)
        )
    )
)

(define-public (update-alert-status (alert-id uint) (new-status (string-ascii 15)))
    (begin
        (asserts! (is-authorized-reporter tx-sender) ERR_UNAUTHORIZED)
        (let ((alert-info (unwrap! (map-get? threat-alerts { alert-id: alert-id }) ERR_ALERT_NOT_FOUND)))
            (asserts! (not (is-eq (get status alert-info) "resolved")) ERR_ALREADY_RESOLVED)
            
            (map-set threat-alerts
                { alert-id: alert-id }
                (merge alert-info { status: new-status })
            )
            
            ;; Decrease active alerts count if resolved
            (if (is-eq new-status "resolved")
                (var-set active-alerts (- (var-get active-alerts) u1))
                true
            )
            
            (ok true)
        )
    )
)

;; Ranger Response Functions
(define-public (deploy-ranger-response
    (alert-id uint)
    (ranger-id (string-ascii 20))
    (estimated-arrival uint)
)
    (begin
        (asserts! (is-authorized-reporter tx-sender) ERR_UNAUTHORIZED)
        (asserts! (is-some (map-get? threat-alerts { alert-id: alert-id })) ERR_ALERT_NOT_FOUND)
        
        (let ((new-response-id (+ (var-get response-counter) u1)))
            (map-set ranger-responses
                { response-id: new-response-id }
                {
                    alert-id: alert-id,
                    ranger-id: ranger-id,
                    deployment-time: stacks-block-height,
                    arrival-time: none,
                    response-status: "dispatched",
                    action-taken: "en-route",
                    outcome: "pending",
                    evidence-collected: false,
                    responder: tx-sender
                }
            )
            (var-set response-counter new-response-id)
            (ok new-response-id)
        )
    )
)

(define-public (update-ranger-response
    (response-id uint)
    (action-taken (string-ascii 50))
    (outcome (string-ascii 30))
    (evidence-collected bool)
)
    (begin
        (asserts! (is-authorized-reporter tx-sender) ERR_UNAUTHORIZED)
        (let ((response-info (unwrap! (map-get? ranger-responses { response-id: response-id }) ERR_ALERT_NOT_FOUND)))
            (map-set ranger-responses
                { response-id: response-id }
                (merge response-info {
                    arrival-time: (some stacks-block-height),
                    response-status: "completed",
                    action-taken: action-taken,
                    outcome: outcome,
                    evidence-collected: evidence-collected
                })
            )
            (ok true)
        )
    )
)

;; Law Enforcement Functions
(define-public (notify-law-enforcement
    (alert-id uint)
    (agency (string-ascii 30))
    (severity uint)
)
    (begin
        (asserts! (is-authorized-reporter tx-sender) ERR_UNAUTHORIZED)
        (asserts! (is-some (map-get? threat-alerts { alert-id: alert-id })) ERR_ALERT_NOT_FOUND)
        
        (map-set law-enforcement-alerts
            { alert-id: alert-id }
            {
                agency: agency,
                notification-time: stacks-block-height,
                acknowledged: false,
                case-number: none,
                severity: severity,
                follow-up-required: (>= severity u3)
            }
        )
        (ok true)
    )
)

(define-public (acknowledge-law-enforcement (alert-id uint) (case-number (string-ascii 20)))
    (begin
        (asserts! (is-authorized-reporter tx-sender) ERR_UNAUTHORIZED)
        (let ((enforcement-info (unwrap! (map-get? law-enforcement-alerts { alert-id: alert-id }) ERR_ALERT_NOT_FOUND)))
            (map-set law-enforcement-alerts
                { alert-id: alert-id }
                (merge enforcement-info {
                    acknowledged: true,
                    case-number: (some case-number)
                })
            )
            (ok true)
        )
    )
)

;; Reporter Management Functions
(define-public (authorize-reporter (reporter principal) (clearance-level uint))
    (begin
        (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
        (asserts! (<= clearance-level u5) ERR_INVALID_DATA)
        
        (map-set authorized-reporters
            { reporter: reporter }
            {
                authorized: true,
                clearance-level: clearance-level,
                registration-date: stacks-block-height,
                reports-submitted: u0
            }
        )
        (ok true)
    )
)

(define-public (revoke-reporter (reporter principal))
    (begin
        (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
        (let ((reporter-info (unwrap! (map-get? authorized-reporters { reporter: reporter }) ERR_ALERT_NOT_FOUND)))
            (map-set authorized-reporters
                { reporter: reporter }
                (merge reporter-info { authorized: false })
            )
            (ok true)
        )
    )
)

;; Statistics Functions
(define-public (update-incident-statistics
    (region (string-ascii 20))
    (month uint)
    (resolved-cases uint)
    (average-response-time uint)
)
    (begin
        (asserts! (is-authorized-reporter tx-sender) ERR_UNAUTHORIZED)
        (let ((current-stats (default-to { total-alerts: u0, resolved-cases: u0, prevention-rate: u0, average-response-time: u0 }
                             (map-get? incident-statistics { region: region, month: month })))
              (total-alerts (get total-alerts current-stats))
              (prevention-rate (if (> total-alerts u0) (/ (* resolved-cases u100) total-alerts) u0)))
            
            (map-set incident-statistics
                { region: region, month: month }
                {
                    total-alerts: (+ total-alerts u1),
                    resolved-cases: resolved-cases,
                    prevention-rate: prevention-rate,
                    average-response-time: average-response-time
                }
            )
            (ok true)
        )
    )
)

;; Helper Functions
(define-private (calculate-priority-score (threat-level uint))
    (+ threat-level (* threat-level u10))
)

;; Read-only Functions
(define-read-only (get-alert-info (alert-id uint))
    (map-get? threat-alerts { alert-id: alert-id })
)

(define-read-only (get-ranger-response (response-id uint))
    (map-get? ranger-responses { response-id: response-id })
)

(define-read-only (get-law-enforcement-alert (alert-id uint))
    (map-get? law-enforcement-alerts { alert-id: alert-id })
)

(define-read-only (get-incident-statistics (region (string-ascii 20)) (month uint))
    (map-get? incident-statistics { region: region, month: month })
)

(define-read-only (get-alert-count)
    (var-get alert-counter)
)

(define-read-only (get-response-count)
    (var-get response-counter)
)

(define-read-only (get-active-alerts)
    (var-get active-alerts)
)

(define-read-only (get-total-incidents)
    (var-get total-incidents)
)

(define-read-only (is-reporter-authorized (reporter principal))
    (default-to false (get authorized (map-get? authorized-reporters { reporter: reporter })))
)

(define-read-only (get-reporter-clearance (reporter principal))
    (default-to u0 (get clearance-level (map-get? authorized-reporters { reporter: reporter })))
)

(define-read-only (get-contract-owner)
    CONTRACT_OWNER
)

;; title: poaching-alert-system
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

