;; ========================================================
;; ChainPulse - Stacks Analytics Dashboard
;; chainpulse-analytics.clar
;; ========================================================
;; Tracks on-chain metrics: contract interactions, wallet
;; activity snapshots, and stacking reward events.
;; Data is written by authorized reporters and readable
;; by anyone, making ChainPulse a trustless data layer for
;; the Stacks ecosystem.
;; ========================================================

;; -------------------------------------------------------
;; Constants
;; -------------------------------------------------------

(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-SNAPSHOT-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-REGISTERED (err u102))
(define-constant ERR-INVALID-INPUT (err u103))
(define-constant ERR-REPORTER-NOT-FOUND (err u104))

;; -------------------------------------------------------
;; Data Variables
;; -------------------------------------------------------

;; Global counters
(define-data-var total-snapshots uint u0)
(define-data-var total-contracts-tracked uint u0)
(define-data-var total-reporters uint u0)

;; -------------------------------------------------------
;; Data Maps
;; -------------------------------------------------------

;; Authorized data reporters (e.g. off-chain indexers)
(define-map reporters
  { reporter: principal }
  {
    name: (string-ascii 64),
    registered-at: uint,
    total-submissions: uint,
    is-active: bool
  }
)

;; Per-block network snapshots submitted by reporters
(define-map network-snapshots
  { snapshot-id: uint }
  {
    block-height: uint,
    total-txs: uint,
    active-wallets: uint,
    stx-price-usd-cents: uint,  ;; price in cents to avoid floats
    stacking-participants: uint,
    total-stx-stacked: uint,    ;; in micro-STX
    submitted-by: principal,
    submitted-at: uint
  }
)

;; Track which contracts are being monitored
(define-map tracked-contracts
  { contract-id: uint }
  {
    contract-principal: principal,
    label: (string-ascii 64),
    category: (string-ascii 32),   ;; e.g. "defi", "nft", "dao"
    call-count: uint,
    first-seen-block: uint,
    last-seen-block: uint,
    added-by: principal
  }
)

;; Map contract principal -> contract-id for lookups
(define-map contract-index
  { contract-principal: principal }
  { contract-id: uint }
)

;; Per-wallet activity records
(define-map wallet-stats
  { wallet: principal }
  {
    total-txs: uint,
    first-seen-block: uint,
    last-active-block: uint,
    stx-stacked: uint,
    is-stacking: bool
  }
)

;; -------------------------------------------------------
;; Private Helpers
;; -------------------------------------------------------

(define-private (is-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-active-reporter (who principal))
  (match (map-get? reporters { reporter: who })
    reporter-data (get is-active reporter-data)
    false
  )
)

;; -------------------------------------------------------
;; Reporter Management (Owner Only)
;; -------------------------------------------------------

(define-public (register-reporter (reporter principal) (name (string-ascii 64)))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? reporters { reporter: reporter })) ERR-ALREADY-REGISTERED)
    (asserts! (> (len name) u0) ERR-INVALID-INPUT)
    (map-set reporters
      { reporter: reporter }
      {
        name: name,
        registered-at: stacks-block-height,
        total-submissions: u0,
        is-active: true
      }
    )
    (var-set total-reporters (+ (var-get total-reporters) u1))
    (ok true)
  )
)

(define-public (deactivate-reporter (reporter principal))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (match (map-get? reporters { reporter: reporter })
      reporter-data
        (begin
          (map-set reporters
            { reporter: reporter }
            (merge reporter-data { is-active: false })
          )
          (ok true)
        )
      ERR-REPORTER-NOT-FOUND
    )
  )
)

;; -------------------------------------------------------
;; Network Snapshot Submission (Reporters Only)
;; -------------------------------------------------------

(define-public (submit-network-snapshot
    (total-txs uint)
    (active-wallets uint)
    (stx-price-usd-cents uint)
    (stacking-participants uint)
    (total-stx-stacked uint)
  )
  (let
    (
      (snapshot-id (+ (var-get total-snapshots) u1))
      (reporter-data (unwrap! (map-get? reporters { reporter: tx-sender }) ERR-NOT-AUTHORIZED))
    )
    (asserts! (get is-active reporter-data) ERR-NOT-AUTHORIZED)
    (asserts! (> total-txs u0) ERR-INVALID-INPUT)
    ;; Write snapshot
    (map-set network-snapshots
      { snapshot-id: snapshot-id }
      {
        block-height: stacks-block-height,
        total-txs: total-txs,
        active-wallets: active-wallets,
        stx-price-usd-cents: stx-price-usd-cents,
        stacking-participants: stacking-participants,
        total-stx-stacked: total-stx-stacked,
        submitted-by: tx-sender,
        submitted-at: stacks-block-height
      }
    )
    ;; Update reporter submission count
    (map-set reporters
      { reporter: tx-sender }
      (merge reporter-data { total-submissions: (+ (get total-submissions reporter-data) u1) })
    )
    (var-set total-snapshots snapshot-id)
    (ok snapshot-id)
  )
)

;; -------------------------------------------------------
;; Contract Tracking (Reporters Only)
;; -------------------------------------------------------

(define-public (track-contract
    (contract-principal principal)
    (label (string-ascii 64))
    (category (string-ascii 32))
  )
  (let
    (
      (contract-id (+ (var-get total-contracts-tracked) u1))
    )
    (asserts! (is-active-reporter tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? contract-index { contract-principal: contract-principal })) ERR-ALREADY-REGISTERED)
    (asserts! (> (len label) u0) ERR-INVALID-INPUT)
    (map-set tracked-contracts
      { contract-id: contract-id }
      {
        contract-principal: contract-principal,
        label: label,
        category: category,
        call-count: u0,
        first-seen-block: stacks-block-height,
        last-seen-block: stacks-block-height,
        added-by: tx-sender
      }
    )
    (map-set contract-index
      { contract-principal: contract-principal }
      { contract-id: contract-id }
    )
    (var-set total-contracts-tracked contract-id)
    (ok contract-id)
  )
)

(define-public (increment-contract-calls (contract-principal principal) (call-count uint))
  (let
    (
      (index (unwrap! (map-get? contract-index { contract-principal: contract-principal }) ERR-SNAPSHOT-NOT-FOUND))
      (contract-id (get contract-id index))
      (contract-data (unwrap! (map-get? tracked-contracts { contract-id: contract-id }) ERR-SNAPSHOT-NOT-FOUND))
    )
    (asserts! (is-active-reporter tx-sender) ERR-NOT-AUTHORIZED)
    (map-set tracked-contracts
      { contract-id: contract-id }
      (merge contract-data {
        call-count: (+ (get call-count contract-data) call-count),
        last-seen-block: stacks-block-height
      })
    )
    (ok true)
  )
)

;; -------------------------------------------------------
;; Wallet Stats (Reporters Only)
;; -------------------------------------------------------

(define-public (upsert-wallet-stats
    (wallet principal)
    (total-txs uint)
    (stx-stacked uint)
    (is-stacking bool)
  )
  (begin
    (asserts! (is-active-reporter tx-sender) ERR-NOT-AUTHORIZED)
    (match (map-get? wallet-stats { wallet: wallet })
      existing
        (map-set wallet-stats
          { wallet: wallet }
          (merge existing {
            total-txs: (+ (get total-txs existing) total-txs),
            last-active-block: stacks-block-height,
            stx-stacked: stx-stacked,
            is-stacking: is-stacking
          })
        )
      ;; New wallet entry
      (map-set wallet-stats
        { wallet: wallet }
        {
          total-txs: total-txs,
          first-seen-block: stacks-block-height,
          last-active-block: stacks-block-height,
          stx-stacked: stx-stacked,
          is-stacking: is-stacking
        }
      )
    )
    (ok true)
  )
)

;; -------------------------------------------------------
;; Read-Only Functions (Public)
;; -------------------------------------------------------

(define-read-only (get-snapshot (snapshot-id uint))
  (map-get? network-snapshots { snapshot-id: snapshot-id })
)

(define-read-only (get-latest-snapshot)
  (map-get? network-snapshots { snapshot-id: (var-get total-snapshots) })
)

(define-read-only (get-contract-stats (contract-principal principal))
  (match (map-get? contract-index { contract-principal: contract-principal })
    index (map-get? tracked-contracts { contract-id: (get contract-id index) })
    none
  )
)

(define-read-only (get-wallet-stats (wallet principal))
  (map-get? wallet-stats { wallet: wallet })
)

(define-read-only (get-reporter-info (reporter principal))
  (map-get? reporters { reporter: reporter })
)

(define-read-only (get-global-stats)
  {
    total-snapshots: (var-get total-snapshots),
    total-contracts-tracked: (var-get total-contracts-tracked),
    total-reporters: (var-get total-reporters)
  }
)

(define-read-only (get-contract-by-id (contract-id uint))
  (map-get? tracked-contracts { contract-id: contract-id })
)
