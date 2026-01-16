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
(define-data-var treasury-recipient principal tx-sender)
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

;; ==============================================
;; POLICY BUNDLE MANAGEMENT FEATURE
;; ==============================================

;; Bundle-specific error constants
(define-constant ERR-BUNDLE-NOT-FOUND (err u200))
(define-constant ERR-BUNDLE-EXPIRED (err u201))
(define-constant ERR-INVALID-BUNDLE (err u202))
(define-constant ERR-ALREADY-PURCHASED (err u203))
(define-constant ERR-INSUFFICIENT-PAYMENT (err u204))
(define-constant ERR-BUNDLE-INACTIVE (err u205))
(define-constant ERR-INVALID-COVERAGE-COUNT (err u206))

;; Bundle management variables
(define-data-var next-bundle-id uint u1)
(define-data-var bundle-creation-fee uint u100000)
(define-data-var max-coverage-types uint u5)
(define-data-var bundle-duration uint u1440)

;; Bundle definition map
(define-map policy-bundles
    { bundle-id: uint }
    {
        creator: principal,
        name: (string-ascii 50),
        coverage-types: (list 5 (string-ascii 30)),
        base-premium: uint,
        discount-rate: uint,
        expiry-block: uint,
        active: bool,
        total-purchases: uint,
    }
)

;; User bundle purchases
(define-map user-bundles
    {
        user: principal,
        bundle-id: uint,
    }
    {
        purchase-block: uint,
        expiry-block: uint,
        premium-paid: uint,
        active: bool,
        auto-renew: bool,
    }
)

;; Bundle statistics
(define-map bundle-stats
    { bundle-id: uint }
    {
        total-revenue: uint,
        active-policies: uint,
        claims-filed: uint,
        claims-paid: uint,
    }
)

;; Read-only functions for bundles
(define-read-only (get-bundle-details (bundle-id uint))
    (map-get? policy-bundles { bundle-id: bundle-id })
)

(define-read-only (get-user-bundle-status
        (user principal)
        (bundle-id uint)
    )
    (map-get? user-bundles {
        user: user,
        bundle-id: bundle-id,
    })
)

(define-read-only (get-bundle-analytics (bundle-id uint))
    (map-get? bundle-stats { bundle-id: bundle-id })
)

(define-read-only (get-next-bundle-id)
    (ok (var-get next-bundle-id))
)

(define-read-only (get-bundle-creation-fee)
    (ok (var-get bundle-creation-fee))
)

(define-read-only (get-bundle-duration)
    (ok (var-get bundle-duration))
)

;; Calculate discount based on coverage count
(define-private (calculate-bundle-discount
        (coverage-count uint)
        (base-premium uint)
    )
    (let (
            (discount-percentage (if (>= coverage-count u5)
                u20
                (if (>= coverage-count u4)
                    u15
                    (if (>= coverage-count u3)
                        u10
                        u0
                    )
                )
            ))
            (discount-amount (/ (* base-premium discount-percentage) u100))
        )
        (- base-premium discount-amount)
    )
)

;; Create a new policy bundle
(define-public (create-bundle
        (name (string-ascii 50))
        (coverage-types (list 5 (string-ascii 30)))
        (base-premium uint)
        (duration uint)
    )
    (let (
            (bundle-id (var-get next-bundle-id))
            (current-height (get-block-height))
            (expiry-block (+ current-height duration))
            (coverage-count (len coverage-types))
        )
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
        (asserts!
            (and (> coverage-count u2) (<= coverage-count (var-get max-coverage-types)))
            ERR-INVALID-COVERAGE-COUNT
        )
        (asserts! (> base-premium (var-get minimum-premium)) ERR-INVALID-AMOUNT)
        (asserts! (> duration u100) ERR-INVALID-AMOUNT)
        (try! (stx-transfer? (var-get bundle-creation-fee) tx-sender
            (as-contract tx-sender)
        ))

        (map-set policy-bundles { bundle-id: bundle-id } {
            creator: tx-sender,
            name: name,
            coverage-types: coverage-types,
            base-premium: base-premium,
            discount-rate: (if (>= coverage-count u5)
                u20
                (if (>= coverage-count u4)
                    u15
                    (if (>= coverage-count u3)
                        u10
                        u0
                    )
                )
            ),
            expiry-block: expiry-block,
            active: true,
            total-purchases: u0,
        })

        (map-set bundle-stats { bundle-id: bundle-id } {
            total-revenue: u0,
            active-policies: u0,
            claims-filed: u0,
            claims-paid: u0,
        })

        (var-set next-bundle-id (+ bundle-id u1))
        (ok bundle-id)
    )
)

;; Purchase a policy bundle
(define-public (purchase-bundle
        (bundle-id uint)
        (auto-renew bool)
    )
    (let (
            (bundle (unwrap! (get-bundle-details bundle-id) ERR-BUNDLE-NOT-FOUND))
            (current-height (get-block-height))
            (bundle-expiry (+ current-height (var-get bundle-duration)))
            (coverage-count (len (get coverage-types bundle)))
            (discounted-premium (calculate-bundle-discount coverage-count (get base-premium bundle)))
            (existing-purchase (get-user-bundle-status tx-sender bundle-id))
        )
        (asserts! (get active bundle) ERR-BUNDLE-INACTIVE)
        (asserts! (< current-height (get expiry-block bundle)) ERR-BUNDLE-EXPIRED)
        (asserts! (is-none existing-purchase) ERR-ALREADY-PURCHASED)
        (try! (stx-transfer? discounted-premium tx-sender (as-contract tx-sender)))

        (map-set user-bundles {
            user: tx-sender,
            bundle-id: bundle-id,
        } {
            purchase-block: current-height,
            expiry-block: bundle-expiry,
            premium-paid: discounted-premium,
            active: true,
            auto-renew: auto-renew,
        })

        ;; Update bundle statistics
        (map-set policy-bundles { bundle-id: bundle-id }
            (merge bundle { total-purchases: (+ (get total-purchases bundle) u1) })
        )

        (let ((stats (default-to {
                total-revenue: u0,
                active-policies: u0,
                claims-filed: u0,
                claims-paid: u0,
            }
                (get-bundle-analytics bundle-id)
            )))
            (map-set bundle-stats { bundle-id: bundle-id } {
                total-revenue: (+ (get total-revenue stats) discounted-premium),
                active-policies: (+ (get active-policies stats) u1),
                claims-filed: (get claims-filed stats),
                claims-paid: (get claims-paid stats),
            })
        )

        (ok discounted-premium)
    )
)

;; Renew a bundle subscription
(define-public (renew-bundle (bundle-id uint))
    (let (
            (bundle (unwrap! (get-bundle-details bundle-id) ERR-BUNDLE-NOT-FOUND))
            (user-bundle (unwrap! (get-user-bundle-status tx-sender bundle-id)
                ERR-BUNDLE-NOT-FOUND
            ))
            (current-height (get-block-height))
            (new-expiry (+ current-height (var-get bundle-duration)))
            (coverage-count (len (get coverage-types bundle)))
            (renewal-premium (calculate-bundle-discount coverage-count (get base-premium bundle)))
        )
        (asserts! (get active bundle) ERR-BUNDLE-INACTIVE)
        (asserts! (get active user-bundle) ERR-BUNDLE-INACTIVE)
        (asserts! (get auto-renew user-bundle) ERR-NOT-AUTHORIZED)
        (asserts! (>= current-height (- (get expiry-block user-bundle) u50))
            ERR-INVALID-AMOUNT
        )
        (try! (stx-transfer? renewal-premium tx-sender (as-contract tx-sender)))

        (map-set user-bundles {
            user: tx-sender,
            bundle-id: bundle-id,
        }
            (merge user-bundle {
                expiry-block: new-expiry,
                premium-paid: renewal-premium,
            })
        )

        ;; Update bundle revenue
        (let ((stats (default-to {
                total-revenue: u0,
                active-policies: u0,
                claims-filed: u0,
                claims-paid: u0,
            }
                (get-bundle-analytics bundle-id)
            )))
            (map-set bundle-stats { bundle-id: bundle-id }
                (merge stats { total-revenue: (+ (get total-revenue stats) renewal-premium) })
            )
        )

        (ok true)
    )
)

;; Deactivate user's bundle
(define-public (deactivate-bundle (bundle-id uint))
    (let ((user-bundle (unwrap! (get-user-bundle-status tx-sender bundle-id)
            ERR-BUNDLE-NOT-FOUND
        )))
        (asserts! (get active user-bundle) ERR-BUNDLE-INACTIVE)
        (map-set user-bundles {
            user: tx-sender,
            bundle-id: bundle-id,
        }
            (merge user-bundle { active: false })
        )

        ;; Update active policies count
        (let ((stats (default-to {
                total-revenue: u0,
                active-policies: u0,
                claims-filed: u0,
                claims-paid: u0,
            }
                (get-bundle-analytics bundle-id)
            )))
            (map-set bundle-stats { bundle-id: bundle-id }
                (merge stats { active-policies: (if (> (get active-policies stats) u0)
                    (- (get active-policies stats) u1)
                    u0
                ) }
                ))
        )

        (ok true)
    )
)

;; Update bundle pricing (admin only)
(define-public (update-bundle-pricing
        (bundle-id uint)
        (new-base-premium uint)
    )
    (let ((bundle (unwrap! (get-bundle-details bundle-id) ERR-BUNDLE-NOT-FOUND)))
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
        (asserts! (> new-base-premium (var-get minimum-premium))
            ERR-INVALID-AMOUNT
        )
        (map-set policy-bundles { bundle-id: bundle-id }
            (merge bundle { base-premium: new-base-premium })
        )
        (ok true)
    )
)

;; Toggle bundle active status (admin only)
(define-public (toggle-bundle-status (bundle-id uint))
    (let ((bundle (unwrap! (get-bundle-details bundle-id) ERR-BUNDLE-NOT-FOUND)))
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
        (map-set policy-bundles { bundle-id: bundle-id }
            (merge bundle { active: (not (get active bundle)) })
        )
        (ok (not (get active bundle)))
    )
)

;; Update bundle creation fee (admin only)
(define-public (update-bundle-creation-fee (new-fee uint))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
        (asserts! (> new-fee u0) ERR-INVALID-AMOUNT)
        (ok (var-set bundle-creation-fee new-fee))
    )
)

;; Update bundle duration (admin only)
(define-public (update-bundle-duration (new-duration uint))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
        (asserts! (> new-duration u100) ERR-INVALID-AMOUNT)
        (ok (var-set bundle-duration new-duration))
    )
)

;; Toggle auto-renewal for user bundle
(define-public (toggle-bundle-auto-renewal (bundle-id uint))
    (let ((user-bundle (unwrap! (get-user-bundle-status tx-sender bundle-id)
            ERR-BUNDLE-NOT-FOUND
        )))
        (asserts! (get active user-bundle) ERR-BUNDLE-INACTIVE)
        (map-set user-bundles {
            user: tx-sender,
            bundle-id: bundle-id,
        }
            (merge user-bundle { auto-renew: (not (get auto-renew user-bundle)) })
        )
        (ok (not (get auto-renew user-bundle)))
    )
)

;; Check bundle renewal eligibility
(define-read-only (check-bundle-renewal-eligibility
        (user principal)
        (bundle-id uint)
    )
    (match (get-user-bundle-status user bundle-id)
        user-bundle-data (let (
                (current-height (get-block-height))
                (renewal-window (- (get expiry-block user-bundle-data) u50))
            )
            (ok {
                eligible: (and
                    (get auto-renew user-bundle-data)
                    (get active user-bundle-data)
                    (>= current-height renewal-window)
                    (< current-height (get expiry-block user-bundle-data))
                ),
                bundle-id: bundle-id,
                renewal-window-start: renewal-window,
                expiry: (get expiry-block user-bundle-data),
            })
        )
        ERR-BUNDLE-NOT-FOUND
    )
)

;; Get bundle discount calculation
(define-read-only (get-bundle-discount-preview (bundle-id uint))
    (match (get-bundle-details bundle-id)
        bundle-data (let (
                (coverage-count (len (get coverage-types bundle-data)))
                (base-premium (get base-premium bundle-data))
                (discounted-premium (calculate-bundle-discount coverage-count base-premium))
            )
            (ok {
                base-premium: base-premium,
                discounted-premium: discounted-premium,
                discount-amount: (- base-premium discounted-premium),
                discount-rate: (get discount-rate bundle-data),
                coverage-count: coverage-count,
            })
        )
        ERR-BUNDLE-NOT-FOUND
    )
)

(define-read-only (get-treasury-recipient)
    (ok (var-get treasury-recipient))
)

(define-read-only (get-contract-balance)
    (ok (stx-get-balance (as-contract tx-sender)))
)

(define-public (set-treasury-recipient (new-recipient principal))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
        (ok (var-set treasury-recipient new-recipient))
    )
)

(define-public (withdraw-treasury (amount uint))
    (let (
            (contract-principal (as-contract tx-sender))
            (balance (stx-get-balance contract-principal))
            (recipient (var-get treasury-recipient))
        )
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
        (asserts! (> amount u0) ERR-INVALID-AMOUNT)
        (asserts! (<= amount balance) ERR-INSUFFICIENT-BALANCE)
        (try! (as-contract (stx-transfer? amount tx-sender recipient)))
        (ok true)
    )
)
