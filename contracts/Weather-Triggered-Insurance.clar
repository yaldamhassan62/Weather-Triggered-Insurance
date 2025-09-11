(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-AMOUNT (err u101))
(define-constant ERR-POLICY-NOT-FOUND (err u102))
(define-constant ERR-INVALID-WEATHER-DATA (err u103))
(define-constant ERR-POLICY-EXPIRED (err u104))
(define-constant ERR-ALREADY-CLAIMED (err u105))
(define-constant ERR-INSUFFICIENT-BALANCE (err u106))
(define-constant ERR-INVALID-RISK-FACTOR (err u107))
(define-constant ERR-CONDITION-NOT-MET (err u108))

(define-data-var contract-owner principal tx-sender)
(define-data-var oracle-address principal tx-sender)
(define-data-var minimum-premium uint u1000000)
(define-data-var policy-duration uint u144)
(define-data-var base-risk-multiplier uint u100)
(define-data-var max-risk-multiplier uint u300)

(define-map policies
    { policy-id: uint }
    {
        owner: principal,
        premium: uint,
        coverage: uint,
        start-height: uint,
        end-height: uint,
        weather-threshold: uint,
        claimed: bool,
        location-id: uint,
        auto-renewal: bool,
        condition-type: uint,
        rainfall-threshold: uint,
        wind-threshold: uint,
    }
)

(define-map weather-data
    {
        location-id: uint,
        height: uint,
    }
    {
        temperature: uint,
        rainfall: uint,
        wind-speed: uint,
    }
)

(define-map location-stats
    { location-id: uint }
    {
        total-policies: uint,
        total-claims: uint,
        total-payouts: uint,
    }
)

(define-map location-risk-factors
    { location-id: uint }
    {
        historical-claim-rate: uint,
        severity-multiplier: uint,
        seasonal-risk-factor: uint,
        last-updated: uint,
    }
)

(define-map premium-calculations
    {
        location-id: uint,
        coverage-amount: uint,
        condition-type: uint,
    }
    {
        base-premium: uint,
        risk-adjusted-premium: uint,
        risk-score: uint,
    }
)

(define-data-var next-policy-id uint u1)

(define-read-only (get-policy (policy-id uint))
    (map-get? policies { policy-id: policy-id })
)

(define-read-only (get-weather
        (location-id uint)
        (height uint)
    )
    (map-get? weather-data {
        location-id: location-id,
        height: height,
    })
)

(define-read-only (get-location-statistics (location-id uint))
    (map-get? location-stats { location-id: location-id })
)

(define-read-only (get-location-risk-factors (location-id uint))
    (map-get? location-risk-factors { location-id: location-id })
)

(define-read-only (get-premium-calculation
        (location-id uint)
        (coverage-amount uint)
        (condition-type uint)
    )
    (map-get? premium-calculations {
        location-id: location-id,
        coverage-amount: coverage-amount,
        condition-type: condition-type,
    })
)

(define-public (set-oracle-address (new-oracle principal))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
        (ok (var-set oracle-address new-oracle))
    )
)

(define-public (update-minimum-premium (new-minimum uint))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
        (ok (var-set minimum-premium new-minimum))
    )
)

(define-public (calculate-risk-based-premium
        (location-id uint)
        (coverage-amount uint)
        (condition-type uint)
    )
    (let (
            (base-premium (/ (* coverage-amount u5) u100))
            (risk-factors (default-to {
                historical-claim-rate: u10,
                severity-multiplier: u100,
                seasonal-risk-factor: u100,
                last-updated: u0,
            }
                (get-location-risk-factors location-id)
            ))
            (claim-rate (get historical-claim-rate risk-factors))
            (severity (get severity-multiplier risk-factors))
            (seasonal (get seasonal-risk-factor risk-factors))
            (risk-score (/ (+ (* claim-rate u2) severity seasonal) u4))
            (risk-multiplier (if (> risk-score (var-get max-risk-multiplier))
                (var-get max-risk-multiplier)
                (if (< risk-score (var-get base-risk-multiplier))
                    (var-get base-risk-multiplier)
                    risk-score
                )
            ))
            (adjusted-premium (/ (* base-premium risk-multiplier) u100))
        )
        (map-set premium-calculations {
            location-id: location-id,
            coverage-amount: coverage-amount,
            condition-type: condition-type,
        } {
            base-premium: base-premium,
            risk-adjusted-premium: adjusted-premium,
            risk-score: risk-score,
        })
        (ok adjusted-premium)
    )
)

(define-public (purchase-policy
        (premium uint)
        (coverage uint)
        (weather-threshold uint)
        (location-id uint)
        (auto-renewal bool)
        (condition-type uint)
        (rainfall-threshold uint)
        (wind-threshold uint)
    )
    (let (
            (policy-id (var-get next-policy-id))
            (current-height (get-block-height))
            (end-height (+ current-height (var-get policy-duration)))
        )
        (asserts! (>= premium (var-get minimum-premium)) ERR-INVALID-AMOUNT)
        (asserts! (> coverage premium) ERR-INVALID-AMOUNT)
        (asserts! (<= condition-type u3) ERR-INVALID-AMOUNT)
        (try! (stx-transfer? premium tx-sender (as-contract tx-sender)))

        (map-set policies { policy-id: policy-id } {
            owner: tx-sender,
            premium: premium,
            coverage: coverage,
            start-height: current-height,
            end-height: end-height,
            weather-threshold: weather-threshold,
            claimed: false,
            location-id: location-id,
            auto-renewal: auto-renewal,
            condition-type: condition-type,
            rainfall-threshold: rainfall-threshold,
            wind-threshold: wind-threshold,
        })

        (var-set next-policy-id (+ policy-id u1))
        (ok policy-id)
    )
)

(define-public (submit-weather-data
        (location-id uint)
        (temperature uint)
        (rainfall uint)
        (wind-speed uint)
    )
    (begin
        (asserts! (is-eq tx-sender (var-get oracle-address)) ERR-NOT-AUTHORIZED)
        (asserts! (and (>= temperature u0) (<= temperature u50000))
            ERR-INVALID-WEATHER-DATA
        )
        (asserts! (and (>= wind-speed u0) (<= wind-speed u30000))
            ERR-INVALID-WEATHER-DATA
        )
        (map-set weather-data {
            location-id: location-id,
            height: (get-block-height),
        } {
            temperature: temperature,
            rainfall: rainfall,
            wind-speed: wind-speed,
        })
        (ok true)
    )
)

(define-public (claim-payout (policy-id uint))
    (let (
            (policy (unwrap! (get-policy policy-id) ERR-POLICY-NOT-FOUND))
            (current-height (get-block-height))
            (weather-info (unwrap! (get-weather (get location-id policy) current-height)
                ERR-INVALID-WEATHER-DATA
            ))
            (condition-met (check-conditions policy weather-info))
        )
        (asserts! (is-eq (get owner policy) tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (not (get claimed policy)) ERR-ALREADY-CLAIMED)
        (asserts! (<= current-height (get end-height policy)) ERR-POLICY-EXPIRED)

        (if condition-met
            (begin
                (try! (as-contract (stx-transfer? (get coverage policy) tx-sender (get owner policy))))
                (map-set policies { policy-id: policy-id }
                    (merge policy { claimed: true })
                )
                (ok true)
            )
            ERR-CONDITION-NOT-MET
        )
    )
)

(define-private (get-block-height)
    stacks-block-height
)

(define-private (check-conditions
        (policy {
            owner: principal,
            premium: uint,
            coverage: uint,
            start-height: uint,
            end-height: uint,
            weather-threshold: uint,
            claimed: bool,
            location-id: uint,
            auto-renewal: bool,
            condition-type: uint,
            rainfall-threshold: uint,
            wind-threshold: uint,
        })
        (weather-info {
            temperature: uint,
            rainfall: uint,
            wind-speed: uint,
        })
    )
    (let ((condition-type (get condition-type policy)))
        (if (is-eq condition-type u1)
            (> (get temperature weather-info) (get weather-threshold policy))
            (if (is-eq condition-type u2)
                (> (get rainfall weather-info) (get rainfall-threshold policy))
                (if (is-eq condition-type u3)
                    (> (get wind-speed weather-info) (get wind-threshold policy))
                    (and
                        (> (get temperature weather-info)
                            (get weather-threshold policy)
                        )
                        (> (get rainfall weather-info)
                            (get rainfall-threshold policy)
                        )
                    )
                )
            )
        )
    )
)

(define-public (update-policy-duration (new-duration uint))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
        (asserts! (> new-duration u0) ERR-INVALID-AMOUNT)
        (ok (var-set policy-duration new-duration))
    )
)

(define-public (update-location-risk-factors
        (location-id uint)
        (claim-rate uint)
        (severity-multiplier uint)
        (seasonal-factor uint)
    )
    (begin
        (asserts! (is-eq tx-sender (var-get oracle-address)) ERR-NOT-AUTHORIZED)
        (asserts! (<= claim-rate u100) ERR-INVALID-RISK-FACTOR)
        (asserts! (<= severity-multiplier u500) ERR-INVALID-RISK-FACTOR)
        (asserts! (<= seasonal-factor u200) ERR-INVALID-RISK-FACTOR)
        (map-set location-risk-factors { location-id: location-id } {
            historical-claim-rate: claim-rate,
            severity-multiplier: severity-multiplier,
            seasonal-risk-factor: seasonal-factor,
            last-updated: (get-block-height),
        })
        (ok true)
    )
)

(define-public (update-risk-multipliers
        (base-multiplier uint)
        (max-multiplier uint)
    )
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
        (asserts! (and (>= base-multiplier u50) (<= base-multiplier u150))
            ERR-INVALID-RISK-FACTOR
        )
        (asserts! (and (>= max-multiplier u200) (<= max-multiplier u500))
            ERR-INVALID-RISK-FACTOR
        )
        (var-set base-risk-multiplier base-multiplier)
        (var-set max-risk-multiplier max-multiplier)
        (ok true)
    )
)

(define-public (update-location-stats
        (location-id uint)
        (claims uint)
        (payouts uint)
    )
    (begin
        (asserts! (is-eq tx-sender (var-get oracle-address)) ERR-NOT-AUTHORIZED)
        (let ((current-stats (default-to {
                total-policies: u0,
                total-claims: u0,
                total-payouts: u0,
            }
                (get-location-statistics location-id)
            )))
            (map-set location-stats { location-id: location-id } {
                total-policies: (+ (get total-policies current-stats) u1),
                total-claims: (+ (get total-claims current-stats) claims),
                total-payouts: (+ (get total-payouts current-stats) payouts),
            })
        )
        (ok true)
    )
)

(define-read-only (get-contract-owner)
    (ok (var-get contract-owner))
)

(define-read-only (get-oracle-address)
    (ok (var-get oracle-address))
)

(define-read-only (get-minimum-premium)
    (ok (var-get minimum-premium))
)

(define-read-only (get-policy-duration)
    (ok (var-get policy-duration))
)

(define-read-only (get-base-risk-multiplier)
    (ok (var-get base-risk-multiplier))
)

(define-read-only (get-max-risk-multiplier)
    (ok (var-get max-risk-multiplier))
)

(define-public (toggle-auto-renewal (policy-id uint))
    (let ((policy (unwrap! (get-policy policy-id) ERR-POLICY-NOT-FOUND)))
        (asserts! (is-eq (get owner policy) tx-sender) ERR-NOT-AUTHORIZED)
        (map-set policies { policy-id: policy-id }
            (merge policy { auto-renewal: (not (get auto-renewal policy)) })
        )
        (ok (not (get auto-renewal policy)))
    )
)

(define-public (renew-policy (policy-id uint))
    (let (
            (policy (unwrap! (get-policy policy-id) ERR-POLICY-NOT-FOUND))
            (current-height (get-block-height))
            (new-start-height current-height)
            (new-end-height (+ current-height (var-get policy-duration)))
        )
        (asserts! (is-eq (get owner policy) tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (get auto-renewal policy) ERR-NOT-AUTHORIZED)
        (asserts! (>= current-height (- (get end-height policy) u10))
            ERR-POLICY-EXPIRED
        )
        (try! (stx-transfer? (get premium policy) tx-sender (as-contract tx-sender)))

        (map-set policies { policy-id: policy-id }
            (merge policy {
                start-height: new-start-height,
                end-height: new-end-height,
                claimed: false,
            })
        )
        (ok true)
    )
)

(define-read-only (check-renewal-eligibility (policy-id uint))
    (match (get-policy policy-id)
        policy-data (let (
                (current-height (get-block-height))
                (renewal-window (- (get end-height policy-data) u10))
            )
            (ok {
                eligible: (and
                    (get auto-renewal policy-data)
                    (>= current-height renewal-window)
                    (< current-height (get end-height policy-data))
                    (not (get claimed policy-data))
                ),
                policy-id: policy-id,
                renewal-window-start: renewal-window,
                expiry: (get end-height policy-data),
            })
        )
        ERR-POLICY-NOT-FOUND
    )
)
