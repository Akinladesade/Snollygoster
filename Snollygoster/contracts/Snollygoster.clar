;; Snollygoster - Space Asset Trading Protocol
;; A decentralized platform for trading satellites and space resources on Stacks

;; ================================================================================
;; CONSTANTS & ERROR CODES
;; ================================================================================

(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_ALREADY_EXISTS (err u102))
(define-constant ERR_INVALID_PRICE (err u103))
(define-constant ERR_INSUFFICIENT_FUNDS (err u104))
(define-constant ERR_ASSET_NOT_FOR_SALE (err u105))
(define-constant ERR_INVALID_ORBIT (err u106))
(define-constant ERR_INVALID_STATUS (err u107))
(define-constant ERR_LEASE_ACTIVE (err u108))
(define-constant ERR_LEASE_EXPIRED (err u109))
(define-constant ERR_INSUFFICIENT_RESOURCES (err u110))
(define-constant ERR_INVALID_YIELD (err u111))
(define-constant ERR_PAUSED (err u112))
(define-constant ERR_INVALID_PARAMETERS (err u113))
(define-constant ERR_COOLDOWN_ACTIVE (err u114))

;; Platform fee (in basis points, e.g., 250 = 2.5%)
(define-constant PLATFORM_FEE_BP u250)
(define-constant BASIS_POINTS u10000)

;; Orbit types
(define-constant ORBIT_LEO u1)  ;; Low Earth Orbit
(define-constant ORBIT_MEO u2)  ;; Medium Earth Orbit
(define-constant ORBIT_GEO u3)  ;; Geostationary Orbit
(define-constant ORBIT_HEO u4)  ;; High Earth Orbit

;; Asset status
(define-constant STATUS_OPERATIONAL u1)
(define-constant STATUS_MAINTENANCE u2)
(define-constant STATUS_DECOMMISSIONED u3)

;; Resource types
(define-constant RESOURCE_HELIUM3 u1)
(define-constant RESOURCE_PLATINUM u2)
(define-constant RESOURCE_WATER_ICE u3)
(define-constant RESOURCE_RARE_EARTH u4)

;; ================================================================================
;; DATA VARIABLES
;; ================================================================================

(define-data-var asset-id-nonce uint u0)
(define-data-var listing-id-nonce uint u0)
(define-data-var lease-id-nonce uint u0)
(define-data-var resource-id-nonce uint u0)
(define-data-var contract-paused bool false)
(define-data-var platform-treasury principal CONTRACT_OWNER)
(define-data-var total-volume uint u0)

;; ================================================================================
;; DATA MAPS
;; ================================================================================

;; Space assets (satellites)
(define-map space-assets
  { asset-id: uint }
  {
    owner: principal,
    name: (string-ascii 64),
    orbit-type: uint,
    status: uint,
    launch-date: uint,
    mass-kg: uint,
    power-watts: uint,
    data-capacity-mbps: uint,
    created-at: uint,
    last-maintenance: uint
  }
)

;; Asset listings for sale
(define-map asset-listings
  { listing-id: uint }
  {
    asset-id: uint,
    seller: principal,
    price: uint,
    listed-at: uint,
    active: bool
  }
)

;; Asset leasing system
(define-map asset-leases
  { lease-id: uint }
  {
    asset-id: uint,
    lessor: principal,
    lessee: principal,
    price-per-block: uint,
    start-block: uint,
    end-block: uint,
    active: bool
  }
)

;; Space resources (mined/harvested)
(define-map space-resources
  { resource-id: uint }
  {
    owner: principal,
    resource-type: uint,
    quantity: uint,
    quality-grade: uint,
    origin-location: (string-ascii 64),
    certified: bool,
    created-at: uint
  }
)

;; Resource marketplace
(define-map resource-listings
  { resource-id: uint }
  {
    seller: principal,
    price-per-unit: uint,
    quantity-available: uint,
    min-purchase: uint,
    active: bool
  }
)

;; Staking for resource yield generation
(define-map staked-assets
  { asset-id: uint }
  {
    staker: principal,
    stake-amount: uint,
    resource-type: uint,
    yield-per-block: uint,
    last-claim-block: uint,
    total-claimed: uint
  }
)

;; User profiles and reputation
(define-map user-profiles
  { user: principal }
  {
    total-trades: uint,
    total-volume: uint,
    reputation-score: uint,
    joined-at: uint
  }
)

;; Asset ownership index
(define-map asset-owner-index
  { owner: principal, asset-id: uint }
  { exists: bool }
)

;; Operator permissions (for asset management)
(define-map asset-operators
  { asset-id: uint, operator: principal }
  { authorized: bool }
)

;; ================================================================================
;; PRIVATE FUNCTIONS
;; ================================================================================

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount PLATFORM_FEE_BP) BASIS_POINTS)
)

(define-private (is-asset-owner (asset-id uint) (user principal))
  (match (map-get? space-assets { asset-id: asset-id })
    asset (is-eq (get owner asset) user)
    false
  )
)

(define-private (is-valid-orbit (orbit uint))
  (and (>= orbit ORBIT_LEO) (<= orbit ORBIT_HEO))
)

(define-private (is-valid-status (status uint))
  (and (>= status STATUS_OPERATIONAL) (<= status STATUS_DECOMMISSIONED))
)

(define-private (is-valid-resource-type (resource-type uint))
  (and (>= resource-type RESOURCE_HELIUM3) (<= resource-type RESOURCE_RARE_EARTH))
)

(define-private (update-user-stats (user principal) (volume uint))
  (let (
    (profile (default-to 
      { total-trades: u0, total-volume: u0, reputation-score: u100, joined-at: stacks-block-height }
      (map-get? user-profiles { user: user })
    ))
  )
    (map-set user-profiles
      { user: user }
      {
        total-trades: (+ (get total-trades profile) u1),
        total-volume: (+ (get total-volume profile) volume),
        reputation-score: (get reputation-score profile),
        joined-at: (get joined-at profile)
      }
    )
  )
)

;; ================================================================================
;; ASSET MANAGEMENT
;; ================================================================================

(define-public (register-asset 
  (name (string-ascii 64))
  (orbit-type uint)
  (mass-kg uint)
  (power-watts uint)
  (data-capacity-mbps uint)
)
  (let (
    (new-asset-id (+ (var-get asset-id-nonce) u1))
  )
    (asserts! (not (var-get contract-paused)) ERR_PAUSED)
    (asserts! (is-valid-orbit orbit-type) ERR_INVALID_ORBIT)
    (asserts! (> mass-kg u0) ERR_INVALID_PARAMETERS)
    (asserts! (> power-watts u0) ERR_INVALID_PARAMETERS)
    
    (map-set space-assets
      { asset-id: new-asset-id }
      {
        owner: tx-sender,
        name: name,
        orbit-type: orbit-type,
        status: STATUS_OPERATIONAL,
        launch-date: stacks-block-height,
        mass-kg: mass-kg,
        power-watts: power-watts,
        data-capacity-mbps: data-capacity-mbps,
        created-at: stacks-block-height,
        last-maintenance: stacks-block-height
      }
    )
    
    (map-set asset-owner-index
      { owner: tx-sender, asset-id: new-asset-id }
      { exists: true }
    )
    
    (var-set asset-id-nonce new-asset-id)
    (ok new-asset-id)
  )
)

(define-public (update-asset-status (asset-id uint) (new-status uint))
  (let (
    (asset (unwrap! (map-get? space-assets { asset-id: asset-id }) ERR_NOT_FOUND))
  )
    (asserts! (is-eq (get owner asset) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-valid-status new-status) ERR_INVALID_STATUS)
    
    (map-set space-assets
      { asset-id: asset-id }
      (merge asset { 
        status: new-status,
        last-maintenance: (if (is-eq new-status STATUS_MAINTENANCE) stacks-block-height (get last-maintenance asset))
      })
    )
    (ok true)
  )
)

(define-public (authorize-operator (asset-id uint) (operator principal))
  (let (
    (asset (unwrap! (map-get? space-assets { asset-id: asset-id }) ERR_NOT_FOUND))
  )
    (asserts! (is-eq (get owner asset) tx-sender) ERR_UNAUTHORIZED)
    
    (map-set asset-operators
      { asset-id: asset-id, operator: operator }
      { authorized: true }
    )
    (ok true)
  )
)

(define-public (revoke-operator (asset-id uint) (operator principal))
  (let (
    (asset (unwrap! (map-get? space-assets { asset-id: asset-id }) ERR_NOT_FOUND))
  )
    (asserts! (is-eq (get owner asset) tx-sender) ERR_UNAUTHORIZED)
    
    (map-delete asset-operators { asset-id: asset-id, operator: operator })
    (ok true)
  )
)

;; ================================================================================
;; MARKETPLACE - ASSET SALES
;; ================================================================================

(define-public (list-asset-for-sale (asset-id uint) (price uint))
  (let (
    (asset (unwrap! (map-get? space-assets { asset-id: asset-id }) ERR_NOT_FOUND))
    (new-listing-id (+ (var-get listing-id-nonce) u1))
  )
    (asserts! (not (var-get contract-paused)) ERR_PAUSED)
    (asserts! (is-eq (get owner asset) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (> price u0) ERR_INVALID_PRICE)
    (asserts! (is-eq (get status asset) STATUS_OPERATIONAL) ERR_INVALID_STATUS)
    
    (map-set asset-listings
      { listing-id: new-listing-id }
      {
        asset-id: asset-id,
        seller: tx-sender,
        price: price,
        listed-at: stacks-block-height,
        active: true
      }
    )
    
    (var-set listing-id-nonce new-listing-id)
    (ok new-listing-id)
  )
)

(define-public (cancel-listing (listing-id uint))
  (let (
    (listing (unwrap! (map-get? asset-listings { listing-id: listing-id }) ERR_NOT_FOUND))
  )
    (asserts! (is-eq (get seller listing) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (get active listing) ERR_ASSET_NOT_FOR_SALE)
    
    (map-set asset-listings
      { listing-id: listing-id }
      (merge listing { active: false })
    )
    (ok true)
  )
)

(define-public (purchase-asset (listing-id uint))
  (let (
    (listing (unwrap! (map-get? asset-listings { listing-id: listing-id }) ERR_NOT_FOUND))
    (asset (unwrap! (map-get? space-assets { asset-id: (get asset-id listing) }) ERR_NOT_FOUND))
    (price (get price listing))
    (platform-fee (calculate-platform-fee price))
    (seller-payment (- price platform-fee))
  )
    (asserts! (not (var-get contract-paused)) ERR_PAUSED)
    (asserts! (get active listing) ERR_ASSET_NOT_FOR_SALE)
    (asserts! (not (is-eq tx-sender (get seller listing))) ERR_UNAUTHORIZED)
    
    ;; Transfer payment to seller
    (try! (stx-transfer? seller-payment tx-sender (get seller listing)))
    
    ;; Transfer platform fee
    (try! (stx-transfer? platform-fee tx-sender (var-get platform-treasury)))
    
    ;; Transfer asset ownership
    (map-delete asset-owner-index { owner: (get owner asset), asset-id: (get asset-id listing) })
    
    (map-set space-assets
      { asset-id: (get asset-id listing) }
      (merge asset { owner: tx-sender })
    )
    
    (map-set asset-owner-index
      { owner: tx-sender, asset-id: (get asset-id listing) }
      { exists: true }
    )
    
    ;; Deactivate listing
    (map-set asset-listings
      { listing-id: listing-id }
      (merge listing { active: false })
    )
    
    ;; Update statistics
    (update-user-stats tx-sender price)
    (update-user-stats (get seller listing) price)
    (var-set total-volume (+ (var-get total-volume) price))
    
    (ok (get asset-id listing))
  )
)

;; ================================================================================
;; LEASING SYSTEM
;; ================================================================================

(define-public (create-lease 
  (asset-id uint)
  (lessee principal)
  (price-per-block uint)
  (duration-blocks uint)
)
  (let (
    (asset (unwrap! (map-get? space-assets { asset-id: asset-id }) ERR_NOT_FOUND))
    (new-lease-id (+ (var-get lease-id-nonce) u1))
    (end-block (+ stacks-block-height duration-blocks))
  )
    (asserts! (not (var-get contract-paused)) ERR_PAUSED)
    (asserts! (is-eq (get owner asset) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (> price-per-block u0) ERR_INVALID_PRICE)
    (asserts! (> duration-blocks u0) ERR_INVALID_PARAMETERS)
    (asserts! (is-eq (get status asset) STATUS_OPERATIONAL) ERR_INVALID_STATUS)
    
    (map-set asset-leases
      { lease-id: new-lease-id }
      {
        asset-id: asset-id,
        lessor: tx-sender,
        lessee: lessee,
        price-per-block: price-per-block,
        start-block: stacks-block-height,
        end-block: end-block,
        active: true
      }
    )
    
    (var-set lease-id-nonce new-lease-id)
    (ok new-lease-id)
  )
)

(define-public (pay-lease (lease-id uint) (blocks-to-pay uint))
  (let (
    (lease (unwrap! (map-get? asset-leases { lease-id: lease-id }) ERR_NOT_FOUND))
    (payment (* (get price-per-block lease) blocks-to-pay))
    (platform-fee (calculate-platform-fee payment))
    (lessor-payment (- payment platform-fee))
  )
    (asserts! (not (var-get contract-paused)) ERR_PAUSED)
    (asserts! (get active lease) ERR_LEASE_EXPIRED)
    (asserts! (is-eq tx-sender (get lessee lease)) ERR_UNAUTHORIZED)
    (asserts! (<= stacks-block-height (get end-block lease)) ERR_LEASE_EXPIRED)
    
    ;; Transfer payment to lessor
    (try! (stx-transfer? lessor-payment tx-sender (get lessor lease)))
    
    ;; Transfer platform fee
    (try! (stx-transfer? platform-fee tx-sender (var-get platform-treasury)))
    
    (ok true)
  )
)

(define-public (terminate-lease (lease-id uint))
  (let (
    (lease (unwrap! (map-get? asset-leases { lease-id: lease-id }) ERR_NOT_FOUND))
  )
    (asserts! (or 
      (is-eq tx-sender (get lessor lease))
      (is-eq tx-sender (get lessee lease))
    ) ERR_UNAUTHORIZED)
    
    (map-set asset-leases
      { lease-id: lease-id }
      (merge lease { active: false })
    )
    (ok true)
  )
)

;; ================================================================================
;; SPACE RESOURCES
;; ================================================================================

(define-public (register-resource
  (resource-type uint)
  (quantity uint)
  (quality-grade uint)
  (origin-location (string-ascii 64))
)
  (let (
    (new-resource-id (+ (var-get resource-id-nonce) u1))
  )
    (asserts! (not (var-get contract-paused)) ERR_PAUSED)
    (asserts! (is-valid-resource-type resource-type) ERR_INVALID_PARAMETERS)
    (asserts! (> quantity u0) ERR_INVALID_PARAMETERS)
    (asserts! (and (>= quality-grade u1) (<= quality-grade u100)) ERR_INVALID_PARAMETERS)
    
    (map-set space-resources
      { resource-id: new-resource-id }
      {
        owner: tx-sender,
        resource-type: resource-type,
        quantity: quantity,
        quality-grade: quality-grade,
        origin-location: origin-location,
        certified: false,
        created-at: stacks-block-height
      }
    )
    
    (var-set resource-id-nonce new-resource-id)
    (ok new-resource-id)
  )
)

(define-public (list-resource-for-sale
  (resource-id uint)
  (price-per-unit uint)
  (quantity-available uint)
  (min-purchase uint)
)
  (let (
    (resource (unwrap! (map-get? space-resources { resource-id: resource-id }) ERR_NOT_FOUND))
  )
    (asserts! (not (var-get contract-paused)) ERR_PAUSED)
    (asserts! (is-eq (get owner resource) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (> price-per-unit u0) ERR_INVALID_PRICE)
    (asserts! (<= quantity-available (get quantity resource)) ERR_INSUFFICIENT_RESOURCES)
    (asserts! (<= min-purchase quantity-available) ERR_INVALID_PARAMETERS)
    
    (map-set resource-listings
      { resource-id: resource-id }
      {
        seller: tx-sender,
        price-per-unit: price-per-unit,
        quantity-available: quantity-available,
        min-purchase: min-purchase,
        active: true
      }
    )
    (ok true)
  )
)

(define-public (purchase-resource (resource-id uint) (quantity uint))
  (let (
    (resource (unwrap! (map-get? space-resources { resource-id: resource-id }) ERR_NOT_FOUND))
    (listing (unwrap! (map-get? resource-listings { resource-id: resource-id }) ERR_NOT_FOUND))
    (total-price (* (get price-per-unit listing) quantity))
    (platform-fee (calculate-platform-fee total-price))
    (seller-payment (- total-price platform-fee))
  )
    (asserts! (not (var-get contract-paused)) ERR_PAUSED)
    (asserts! (get active listing) ERR_ASSET_NOT_FOR_SALE)
    (asserts! (>= quantity (get min-purchase listing)) ERR_INVALID_PARAMETERS)
    (asserts! (<= quantity (get quantity-available listing)) ERR_INSUFFICIENT_RESOURCES)
    
    ;; Transfer payment
    (try! (stx-transfer? seller-payment tx-sender (get seller listing)))
    (try! (stx-transfer? platform-fee tx-sender (var-get platform-treasury)))
    
    ;; Update resource quantities
    (map-set space-resources
      { resource-id: resource-id }
      (merge resource { quantity: (- (get quantity resource) quantity) })
    )
    
    (map-set resource-listings
      { resource-id: resource-id }
      (merge listing { quantity-available: (- (get quantity-available listing) quantity) })
    )
    
    ;; Create new resource entry for buyer
    (let ((new-resource-id (+ (var-get resource-id-nonce) u1)))
      (map-set space-resources
        { resource-id: new-resource-id }
        {
          owner: tx-sender,
          resource-type: (get resource-type resource),
          quantity: quantity,
          quality-grade: (get quality-grade resource),
          origin-location: (get origin-location resource),
          certified: (get certified resource),
          created-at: stacks-block-height
        }
      )
      (var-set resource-id-nonce new-resource-id)
    )
    
    (update-user-stats tx-sender total-price)
    (update-user-stats (get seller listing) total-price)
    
    (ok true)
  )
)

;; ================================================================================
;; STAKING & YIELD GENERATION
;; ================================================================================

(define-public (stake-for-yield
  (asset-id uint)
  (stake-amount uint)
  (resource-type uint)
)
  (let (
    (asset (unwrap! (map-get? space-assets { asset-id: asset-id }) ERR_NOT_FOUND))
    (yield-per-block (/ stake-amount u1000))
  )
    (asserts! (not (var-get contract-paused)) ERR_PAUSED)
    (asserts! (is-eq (get owner asset) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (> stake-amount u0) ERR_INVALID_PARAMETERS)
    (asserts! (is-valid-resource-type resource-type) ERR_INVALID_PARAMETERS)
    
    ;; Lock stake
    (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))
    
    (map-set staked-assets
      { asset-id: asset-id }
      {
        staker: tx-sender,
        stake-amount: stake-amount,
        resource-type: resource-type,
        yield-per-block: yield-per-block,
        last-claim-block: stacks-block-height,
        total-claimed: u0
      }
    )
    (ok true)
  )
)

(define-public (claim-yield (asset-id uint))
  (let (
    (stake-info (unwrap! (map-get? staked-assets { asset-id: asset-id }) ERR_NOT_FOUND))
    (blocks-elapsed (- stacks-block-height (get last-claim-block stake-info)))
    (yield-amount (* (get yield-per-block stake-info) blocks-elapsed))
  )
    (asserts! (not (var-get contract-paused)) ERR_PAUSED)
    (asserts! (is-eq (get staker stake-info) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (> blocks-elapsed u0) ERR_INVALID_YIELD)
    
    ;; Create resource yield
    (let ((new-resource-id (+ (var-get resource-id-nonce) u1)))
      (map-set space-resources
        { resource-id: new-resource-id }
        {
          owner: tx-sender,
          resource-type: (get resource-type stake-info),
          quantity: yield-amount,
          quality-grade: u75,
          origin-location: "Staking Yield",
          certified: true,
          created-at: stacks-block-height
        }
      )
      (var-set resource-id-nonce new-resource-id)
    )
    
    (map-set staked-assets
      { asset-id: asset-id }
      (merge stake-info {
        last-claim-block: stacks-block-height,
        total-claimed: (+ (get total-claimed stake-info) yield-amount)
      })
    )
    
    (ok yield-amount)
  )
)

(define-public (unstake-asset (asset-id uint))
  (let (
    (stake-info (unwrap! (map-get? staked-assets { asset-id: asset-id }) ERR_NOT_FOUND))
  )
    (asserts! (is-eq (get staker stake-info) tx-sender) ERR_UNAUTHORIZED)
    
    ;; Claim remaining yield first
    (try! (claim-yield asset-id))
    
    ;; Return stake
    (try! (as-contract (stx-transfer? (get stake-amount stake-info) tx-sender (get staker stake-info))))
    
    (map-delete staked-assets { asset-id: asset-id })
    (ok true)
  )
)

;; ================================================================================
;; ADMIN FUNCTIONS
;; ================================================================================

(define-public (set-contract-paused (paused bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set contract-paused paused)
    (ok true)
  )
)

(define-public (set-platform-treasury (new-treasury principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set platform-treasury new-treasury)
    (ok true)
  )
)

(define-public (certify-resource (resource-id uint))
  (let (
    (resource (unwrap! (map-get? space-resources { resource-id: resource-id }) ERR_NOT_FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    (map-set space-resources
      { resource-id: resource-id }
      (merge resource { certified: true })
    )
    (ok true)
  )
)

;; ================================================================================
;; READ-ONLY FUNCTIONS
;; ================================================================================

(define-read-only (get-asset (asset-id uint))
  (map-get? space-assets { asset-id: asset-id })
)

(define-read-only (get-listing (listing-id uint))
  (map-get? asset-listings { listing-id: listing-id })
)

(define-read-only (get-lease (lease-id uint))
  (map-get? asset-leases { lease-id: lease-id })
)

(define-read-only (get-resource (resource-id uint))
  (map-get? space-resources { resource-id: resource-id })
)

(define-read-only (get-resource-listing (resource-id uint))
  (map-get? resource-listings { resource-id: resource-id })
)

(define-read-only (get-staked-asset (asset-id uint))
  (map-get? staked-assets { asset-id: asset-id })
)

(define-read-only (get-user-profile (user principal))
  (map-get? user-profiles { user: user })
)

(define-read-only (is-asset-operator (asset-id uint) (operator principal))
  (default-to false (get authorized (map-get? asset-operators { asset-id: asset-id, operator: operator })))
)

(define-read-only (get-contract-stats)
  {
    total-assets: (var-get asset-id-nonce),
    total-listings: (var-get listing-id-nonce),
    total-leases: (var-get lease-id-nonce),
    total-resources: (var-get resource-id-nonce),
    total-volume: (var-get total-volume),
    paused: (var-get contract-paused)
  }
)

(define-read-only (calculate-pending-yield (asset-id uint))
  (match (map-get? staked-assets { asset-id: asset-id })
    stake-info
      (let (
        (blocks-elapsed (- stacks-block-height (get last-claim-block stake-info)))
      )
        (ok (* (get yield-per-block stake-info) blocks-elapsed))
      )
    ERR_NOT_FOUND
  )
)

(define-read-only (get-lease-cost (lease-id uint) (blocks uint))
  (match (map-get? asset-leases { lease-id: lease-id })
    lease-info
      (ok (* (get price-per-block lease-info) blocks))
    ERR_NOT_FOUND
  )
)

(define-read-only (is-lease-active (lease-id uint))
  (match (map-get? asset-leases { lease-id: lease-id })
    lease-info
      (ok (and 
        (get active lease-info)
        (<= stacks-block-height (get end-block lease-info))
      ))
    ERR_NOT_FOUND
  )
)

;; ================================================================================
;; ADVANCED FEATURES
;; ================================================================================

;; Batch operations for efficiency
(define-public (batch-list-resources 
  (resource-ids (list 10 uint))
  (price-per-unit uint)
  (min-purchase uint)
)
  (begin
    (asserts! (not (var-get contract-paused)) ERR_PAUSED)
    (asserts! (> price-per-unit u0) ERR_INVALID_PRICE)
    
    (ok (map batch-list-helper resource-ids))
  )
)

(define-private (batch-list-helper (resource-id uint))
  (match (map-get? space-resources { resource-id: resource-id })
    resource
      (if (is-eq (get owner resource) tx-sender)
        (begin
          (map-set resource-listings
            { resource-id: resource-id }
            {
              seller: tx-sender,
              price-per-unit: u1000000,
              quantity-available: (get quantity resource),
              min-purchase: u1,
              active: true
            }
          )
          true
        )
        false
      )
    false
  )
)

;; Price discovery mechanism
(define-map price-history
  { asset-id: uint, block: uint }
  { price: uint }
)

(define-public (record-sale-price (asset-id uint) (price uint))
  (begin
    (map-set price-history
      { asset-id: asset-id, block: stacks-block-height }
      { price: price }
    )
    (ok true)
  )
)

;; Asset bundling for package deals
(define-map asset-bundles
  { bundle-id: uint }
  {
    owner: principal,
    asset-ids: (list 10 uint),
    bundle-price: uint,
    active: bool,
    created-at: uint
  }
)

(define-data-var bundle-id-nonce uint u0)

(define-public (create-asset-bundle
  (asset-ids (list 10 uint))
  (bundle-price uint)
)
  (let (
    (new-bundle-id (+ (var-get bundle-id-nonce) u1))
  )
    (asserts! (not (var-get contract-paused)) ERR_PAUSED)
    (asserts! (> bundle-price u0) ERR_INVALID_PRICE)
    (asserts! (> (len asset-ids) u0) ERR_INVALID_PARAMETERS)
    
    ;; Verify ownership of all assets
    (asserts! (is-eq (len asset-ids) (len (filter check-bundle-ownership asset-ids))) ERR_UNAUTHORIZED)
    
    (map-set asset-bundles
      { bundle-id: new-bundle-id }
      {
        owner: tx-sender,
        asset-ids: asset-ids,
        bundle-price: bundle-price,
        active: true,
        created-at: stacks-block-height
      }
    )
    
    (var-set bundle-id-nonce new-bundle-id)
    (ok new-bundle-id)
  )
)

(define-private (check-bundle-ownership (asset-id uint))
  (is-asset-owner asset-id tx-sender)
)

(define-public (purchase-bundle (bundle-id uint))
  (let (
    (bundle (unwrap! (map-get? asset-bundles { bundle-id: bundle-id }) ERR_NOT_FOUND))
    (price (get bundle-price bundle))
    (platform-fee (calculate-platform-fee price))
    (seller-payment (- price platform-fee))
  )
    (asserts! (not (var-get contract-paused)) ERR_PAUSED)
    (asserts! (get active bundle) ERR_ASSET_NOT_FOR_SALE)
    (asserts! (not (is-eq tx-sender (get owner bundle))) ERR_UNAUTHORIZED)
    
    ;; Transfer payment
    (try! (stx-transfer? seller-payment tx-sender (get owner bundle)))
    (try! (stx-transfer? platform-fee tx-sender (var-get platform-treasury)))
    
    ;; Transfer all assets in bundle
    (map transfer-bundle-asset (get asset-ids bundle))
    
    ;; Deactivate bundle
    (map-set asset-bundles
      { bundle-id: bundle-id }
      (merge bundle { active: false })
    )
    
    (update-user-stats tx-sender price)
    (update-user-stats (get owner bundle) price)
    (var-set total-volume (+ (var-get total-volume) price))
    
    (ok true)
  )
)

(define-private (transfer-bundle-asset (asset-id uint))
  (match (map-get? space-assets { asset-id: asset-id })
    asset
      (begin
        (map-delete asset-owner-index { owner: (get owner asset), asset-id: asset-id })
        (map-set space-assets
          { asset-id: asset-id }
          (merge asset { owner: tx-sender })
        )
        (map-set asset-owner-index
          { owner: tx-sender, asset-id: asset-id }
          { exists: true }
        )
        true
      )
    false
  )
)

;; Reputation and governance
(define-public (update-reputation (user principal) (score-change int))
  (let (
    (profile (default-to 
      { total-trades: u0, total-volume: u0, reputation-score: u100, joined-at: stacks-block-height }
      (map-get? user-profiles { user: user })
    ))
    (current-score (get reputation-score profile))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    (map-set user-profiles
      { user: user }
      (merge profile {
        reputation-score: (if (>= score-change 0)
          (+ current-score (to-uint score-change))
          (if (> current-score (to-uint (* score-change -1)))
            (- current-score (to-uint (* score-change -1)))
            u0
          )
        )
      })
    )
    (ok true)
  )
)

;; Escrow for secure high-value trades
(define-map escrow-deals
  { escrow-id: uint }
  {
    buyer: principal,
    seller: principal,
    asset-id: uint,
    price: uint,
    buyer-deposited: bool,
    seller-confirmed: bool,
    completed: bool,
    created-at: uint
  }
)

(define-data-var escrow-id-nonce uint u0)

(define-public (create-escrow
  (seller principal)
  (asset-id uint)
  (price uint)
)
  (let (
    (new-escrow-id (+ (var-get escrow-id-nonce) u1))
    (asset (unwrap! (map-get? space-assets { asset-id: asset-id }) ERR_NOT_FOUND))
  )
    (asserts! (not (var-get contract-paused)) ERR_PAUSED)
    (asserts! (is-eq (get owner asset) seller) ERR_UNAUTHORIZED)
    (asserts! (> price u0) ERR_INVALID_PRICE)
    
    (map-set escrow-deals
      { escrow-id: new-escrow-id }
      {
        buyer: tx-sender,
        seller: seller,
        asset-id: asset-id,
        price: price,
        buyer-deposited: false,
        seller-confirmed: false,
        completed: false,
        created-at: stacks-block-height
      }
    )
    
    (var-set escrow-id-nonce new-escrow-id)
    (ok new-escrow-id)
  )
)

(define-public (deposit-to-escrow (escrow-id uint))
  (let (
    (escrow (unwrap! (map-get? escrow-deals { escrow-id: escrow-id }) ERR_NOT_FOUND))
  )
    (asserts! (not (var-get contract-paused)) ERR_PAUSED)
    (asserts! (is-eq tx-sender (get buyer escrow)) ERR_UNAUTHORIZED)
    (asserts! (not (get buyer-deposited escrow)) ERR_ALREADY_EXISTS)
    (asserts! (not (get completed escrow)) ERR_INVALID_STATUS)
    
    ;; Lock funds in contract
    (try! (stx-transfer? (get price escrow) tx-sender (as-contract tx-sender)))
    
    (map-set escrow-deals
      { escrow-id: escrow-id }
      (merge escrow { buyer-deposited: true })
    )
    (ok true)
  )
)

(define-public (confirm-escrow (escrow-id uint))
  (let (
    (escrow (unwrap! (map-get? escrow-deals { escrow-id: escrow-id }) ERR_NOT_FOUND))
    (asset (unwrap! (map-get? space-assets { asset-id: (get asset-id escrow) }) ERR_NOT_FOUND))
    (platform-fee (calculate-platform-fee (get price escrow)))
    (seller-payment (- (get price escrow) platform-fee))
  )
    (asserts! (not (var-get contract-paused)) ERR_PAUSED)
    (asserts! (is-eq tx-sender (get seller escrow)) ERR_UNAUTHORIZED)
    (asserts! (get buyer-deposited escrow) ERR_INSUFFICIENT_FUNDS)
    (asserts! (not (get completed escrow)) ERR_INVALID_STATUS)
    
    ;; Transfer asset
    (map-delete asset-owner-index { owner: (get owner asset), asset-id: (get asset-id escrow) })
    (map-set space-assets
      { asset-id: (get asset-id escrow) }
      (merge asset { owner: (get buyer escrow) })
    )
    (map-set asset-owner-index
      { owner: (get buyer escrow), asset-id: (get asset-id escrow) }
      { exists: true }
    )
    
    ;; Release funds
    (try! (as-contract (stx-transfer? seller-payment tx-sender (get seller escrow))))
    (try! (as-contract (stx-transfer? platform-fee tx-sender (var-get platform-treasury))))
    
    (map-set escrow-deals
      { escrow-id: escrow-id }
      (merge escrow { 
        seller-confirmed: true,
        completed: true
      })
    )
    
    (update-user-stats (get buyer escrow) (get price escrow))
    (update-user-stats (get seller escrow) (get price escrow))
    (var-set total-volume (+ (var-get total-volume) (get price escrow)))
    
    (ok true)
  )
)

(define-public (cancel-escrow (escrow-id uint))
  (let (
    (escrow (unwrap! (map-get? escrow-deals { escrow-id: escrow-id }) ERR_NOT_FOUND))
  )
    (asserts! (or 
      (is-eq tx-sender (get buyer escrow))
      (is-eq tx-sender (get seller escrow))
    ) ERR_UNAUTHORIZED)
    (asserts! (not (get completed escrow)) ERR_INVALID_STATUS)
    
    ;; Refund buyer if deposited
    (if (get buyer-deposited escrow)
      (try! (as-contract (stx-transfer? (get price escrow) tx-sender (get buyer escrow))))
      true
    )
    
    (map-set escrow-deals
      { escrow-id: escrow-id }
      (merge escrow { completed: true })
    )
    (ok true)
  )
)

;; ================================================================================
;; ADDITIONAL READ-ONLY FUNCTIONS
;; ================================================================================

(define-read-only (get-bundle (bundle-id uint))
  (map-get? asset-bundles { bundle-id: bundle-id })
)

(define-read-only (get-escrow (escrow-id uint))
  (map-get? escrow-deals { escrow-id: escrow-id })
)

(define-read-only (get-platform-treasury)
  (ok (var-get platform-treasury))
)

(define-read-only (is-contract-paused)
  (ok (var-get contract-paused))
)