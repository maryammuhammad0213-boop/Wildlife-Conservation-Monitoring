;; Wildlife Tracking Oracle Contract
;; Manages GPS collar data and camera trap information for comprehensive wildlife population monitoring

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_DEVICE_NOT_FOUND (err u404))
(define-constant ERR_INVALID_DATA (err u400))
(define-constant ERR_DEVICE_EXISTS (err u409))
(define-constant ERR_INVALID_COORDINATES (err u422))

;; Data Variables
(define-data-var device-counter uint u0)
(define-data-var report-counter uint u0)
(define-data-var total-wildlife-count uint u0)

;; Data Maps
(define-map tracking-devices 
    { device-id: uint }
    {
        device-type: (string-ascii 20),
        location: { latitude: int, longitude: int },
        status: (string-ascii 10),
        wildlife-species: (string-ascii 30),
        installed-at: uint,
        last-updated: uint,
        operator: principal
    }
)

(define-map location-data
    { report-id: uint }
    {
        device-id: uint,
        timestamp: uint,
        coordinates: { latitude: int, longitude: int },
        movement-speed: uint,
        battery-level: uint,
        temperature: int,
        activity-level: (string-ascii 10),
        reported-by: principal
    }
)

(define-map population-data
    { species: (string-ascii 30), region: (string-ascii 20) }
    {
        count: uint,
        last-survey: uint,
        health-status: (string-ascii 15),
        breeding-season: bool,
        migration-pattern: (string-ascii 25)
    }
)

(define-map device-operators
    { operator: principal }
    { authorized: bool, registration-date: uint }
)

;; Authorization Functions
(define-private (is-authorized (caller principal))
    (or 
        (is-eq caller CONTRACT_OWNER)
        (default-to false (get authorized (map-get? device-operators { operator: caller })))
    )
)

(define-private (is-contract-owner (caller principal))
    (is-eq caller CONTRACT_OWNER)
)

;; Device Registration Functions
(define-public (register-tracking-device 
    (device-type (string-ascii 20))
    (latitude int)
    (longitude int)
    (wildlife-species (string-ascii 30))
)
    (begin
        (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
        (asserts! (and (>= latitude -900000) (<= latitude 900000)) ERR_INVALID_COORDINATES)
        (asserts! (and (>= longitude -1800000) (<= longitude 1800000)) ERR_INVALID_COORDINATES)
        
        (let ((new-device-id (+ (var-get device-counter) u1)))
            (map-set tracking-devices
                { device-id: new-device-id }
                {
                    device-type: device-type,
                    location: { latitude: latitude, longitude: longitude },
                    status: "active",
                    wildlife-species: wildlife-species,
                    installed-at: stacks-block-height,
                    last-updated: stacks-block-height,
                    operator: tx-sender
                }
            )
            (var-set device-counter new-device-id)
            (ok new-device-id)
        )
    )
)

(define-public (update-device-status (device-id uint) (new-status (string-ascii 10)))
    (begin
        (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
        (let ((device-info (unwrap! (map-get? tracking-devices { device-id: device-id }) ERR_DEVICE_NOT_FOUND)))
            (map-set tracking-devices
                { device-id: device-id }
                (merge device-info { 
                    status: new-status,
                    last-updated: stacks-block-height
                })
            )
            (ok true)
        )
    )
)

;; Location Data Functions
(define-public (submit-location-data
    (device-id uint)
    (latitude int)
    (longitude int)
    (movement-speed uint)
    (battery-level uint)
    (temperature int)
    (activity-level (string-ascii 10))
)
    (begin
        (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
        (asserts! (is-some (map-get? tracking-devices { device-id: device-id })) ERR_DEVICE_NOT_FOUND)
        (asserts! (and (>= latitude -900000) (<= latitude 900000)) ERR_INVALID_COORDINATES)
        (asserts! (and (>= longitude -1800000) (<= longitude 1800000)) ERR_INVALID_COORDINATES)
        (asserts! (<= battery-level u100) ERR_INVALID_DATA)
        
        (let ((new-report-id (+ (var-get report-counter) u1)))
            (map-set location-data
                { report-id: new-report-id }
                {
                    device-id: device-id,
                    timestamp: stacks-block-height,
                    coordinates: { latitude: latitude, longitude: longitude },
                    movement-speed: movement-speed,
                    battery-level: battery-level,
                    temperature: temperature,
                    activity-level: activity-level,
                    reported-by: tx-sender
                }
            )
            (var-set report-counter new-report-id)
            (ok new-report-id)
        )
    )
)

;; Population Management Functions
(define-public (update-population-data
    (species (string-ascii 30))
    (region (string-ascii 20))
    (count uint)
    (health-status (string-ascii 15))
    (breeding-season bool)
    (migration-pattern (string-ascii 25))
)
    (begin
        (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
        (asserts! (> count u0) ERR_INVALID_DATA)
        
        (map-set population-data
            { species: species, region: region }
            {
                count: count,
                last-survey: stacks-block-height,
                health-status: health-status,
                breeding-season: breeding-season,
                migration-pattern: migration-pattern
            }
        )
        (var-set total-wildlife-count (+ (var-get total-wildlife-count) count))
        (ok true)
    )
)

;; Operator Management Functions
(define-public (authorize-operator (operator principal))
    (begin
        (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
        (map-set device-operators
            { operator: operator }
            { authorized: true, registration-date: stacks-block-height }
        )
        (ok true)
    )
)

(define-public (revoke-operator (operator principal))
    (begin
        (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
        (map-set device-operators
            { operator: operator }
            { authorized: false, registration-date: stacks-block-height }
        )
        (ok true)
    )
)

;; Read-only Functions
(define-read-only (get-device-info (device-id uint))
    (map-get? tracking-devices { device-id: device-id })
)

(define-read-only (get-location-report (report-id uint))
    (map-get? location-data { report-id: report-id })
)

(define-read-only (get-population-data (species (string-ascii 30)) (region (string-ascii 20)))
    (map-get? population-data { species: species, region: region })
)

(define-read-only (get-device-count)
    (var-get device-counter)
)

(define-read-only (get-report-count)
    (var-get report-counter)
)

(define-read-only (get-total-wildlife-count)
    (var-get total-wildlife-count)
)

(define-read-only (is-operator-authorized (operator principal))
    (default-to false (get authorized (map-get? device-operators { operator: operator })))
)

(define-read-only (get-contract-owner)
    CONTRACT_OWNER
)

;; title: wildlife-tracking-oracle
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

