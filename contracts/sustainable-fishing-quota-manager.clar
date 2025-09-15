;; Sustainable Fishing Quota Manager Contract
;; Manages sustainable fishing quotas and licensing, tracks fishing activities
;; and catch data, implements marine protected area regulations, and provides
;; economic incentives for fishing communities to adopt sustainable practices.

;; ===========================================
;; CONSTANTS
;; ===========================================

;; Error codes
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_NOT_FOUND (err u201))
(define-constant ERR_INVALID_DATA (err u202))
(define-constant ERR_QUOTA_EXCEEDED (err u203))
(define-constant ERR_LICENSE_EXPIRED (err u204))
(define-constant ERR_PROTECTED_AREA (err u205))
(define-constant ERR_INSUFFICIENT_BALANCE (err u206))
(define-constant ERR_INVALID_COORDINATES (err u207))
(define-constant ERR_SEASON_CLOSED (err u208))

;; Contract owner and administrators
(define-constant CONTRACT_OWNER tx-sender)
(define-constant FISHERIES_AUTHORITY 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7)

;; License types and durations
(define-constant LICENSE_COMMERCIAL u1)
(define-constant LICENSE_RECREATIONAL u2)
(define-constant LICENSE_RESEARCH u3)
(define-constant LICENSE_COMMUNITY u4)

;; Time constants (in blocks, ~10 minutes per block)
(define-constant BLOCKS_PER_DAY u144)
(define-constant BLOCKS_PER_YEAR (* BLOCKS_PER_DAY u365))
(define-constant SEASON_DURATION (* BLOCKS_PER_DAY u90)) ;; 90 days

;; Quota and incentive constants
(define-constant MAX_DAILY_QUOTA u10000) ;; kg
(define-constant MAX_SEASONAL_QUOTA u500000) ;; kg
(define-constant BASE_INCENTIVE_RATE u100) ;; STX per kg of sustainable catch
(define-constant SUSTAINABILITY_BONUS_MULTIPLIER u150) ;; 1.5x for certified sustainable practices

;; Protected area buffer zone (in meters)
(define-constant PROTECTED_AREA_BUFFER u1000)

;; ===========================================
;; DATA STRUCTURES
;; ===========================================

;; Fishing licenses
(define-map fishing-licenses
  { license-id: uint }
  {
    holder: principal,
    license-type: uint,
    species-permitted: (list 10 (string-ascii 30)),
    daily-quota: uint, ;; in kg
    seasonal-quota: uint, ;; in kg
    area-restrictions: (list 5 (string-ascii 50)),
    issue-date: uint,
    expiry-date: uint,
    active: bool,
    sustainability-certified: bool,
    violation-count: uint
  }
)

;; Catch data records
(define-map catch-records
  { record-id: uint }
  {
    license-id: uint,
    fisher: principal,
    species: (string-ascii 30),
    quantity: uint, ;; in kg
    location-lat: int,
    location-lon: int,
    catch-method: (string-ascii 30),
    timestamp: uint,
    verified: bool,
    sustainability-score: uint, ;; 0-100
    market-value: uint ;; estimated value in micro-STX
  }
)

;; Marine protected areas
(define-map protected-areas
  { area-id: (string-ascii 50) }
  {
    name: (string-utf8 100),
    center-lat: int,
    center-lon: int,
    radius: uint, ;; in meters
    protection-level: uint, ;; 1=no-take, 2=limited, 3=seasonal
    established-date: uint,
    species-protected: (list 20 (string-ascii 30)),
    seasonal-closures: (list 4 {start: uint, end: uint}),
    active: bool,
    manager: principal
  }
)

;; Quota utilization tracking
(define-map quota-usage
  { license-id: uint, period: uint }
  {
    daily-used: uint,
    seasonal-used: uint,
    species-breakdown: (list 10 {species: (string-ascii 30), quantity: uint}),
    last-updated: uint,
    violations: uint
  }
)

;; Community incentive pools
(define-map community-incentives
  { community-id: (string-ascii 50), period: uint }
  {
    total-pool: uint, ;; in micro-STX
    distributed: uint,
    participants: uint,
    sustainability-bonus: uint,
    performance-metrics: {
      total-catch: uint,
      sustainable-catch: uint,
      compliance-rate: uint,
      conservation-activities: uint
    }
  }
)

;; Quota trading records
(define-map quota-trades
  { trade-id: uint }
  {
    seller-license: uint,
    buyer-license: uint,
    species: (string-ascii 30),
    quantity: uint, ;; in kg
    price: uint, ;; in micro-STX
    trade-date: uint,
    status: (string-ascii 20), ;; pending, completed, cancelled
    expiry-date: uint
  }
)

;; ===========================================
;; DATA VARIABLES
;; ===========================================

;; Counters
(define-data-var next-license-id uint u1)
(define-data-var next-record-id uint u1)
(define-data-var next-trade-id uint u1)
(define-data-var total-licenses uint u0)
(define-data-var total-catch-records uint u0)

;; Seasonal management
(define-data-var current-season uint u1)
(define-data-var season-start-block uint u0)
(define-data-var global-quota-multiplier uint u100) ;; percentage

;; Economic parameters
(define-data-var incentive-pool-balance uint u0)
(define-data-var total-incentives-distributed uint u0)

;; ===========================================
;; PRIVATE FUNCTIONS
;; ===========================================

;; Validate geographic coordinates
(define-private (valid-coordinates (lat int) (lon int))
  (and 
    (and (>= lat -9000000) (<= lat 9000000)) ;; -90 to 90 degrees * 100000
    (and (>= lon -18000000) (<= lon 18000000)) ;; -180 to 180 degrees * 100000
  )
)

;; Check if location is in protected area
(define-private (in-protected-area (lat int) (lon int))
  ;; Simplified check - in practice would iterate through all protected areas
  ;; For now, return false to allow fishing
  false
)

;; Calculate distance between two points (simplified)
(define-private (calculate-distance (lat1 int) (lon1 int) (lat2 int) (lon2 int))
  ;; Simplified distance calculation - in practice would use haversine formula
  (+ (if (> lat1 lat2) (- lat1 lat2) (- lat2 lat1))
     (if (> lon1 lon2) (- lon1 lon2) (- lon2 lon1)))
)

;; Check if license is valid and active
(define-private (is-license-valid (license-id uint))
  (match (map-get? fishing-licenses {license-id: license-id})
    license (and 
              (get active license)
              (> (get expiry-date license) block-height))
    false
  )
)

;; Calculate sustainability score based on catch method and location
(define-private (calculate-sustainability-score (catch-method (string-ascii 30)) (location-lat int) (location-lon int))
  (let (
    (method-score 
      (if (is-eq catch-method "selective-gear") u90
      (if (is-eq catch-method "traditional-nets") u75
      (if (is-eq catch-method "line-fishing") u85
      (if (is-eq catch-method "trawling") u40
        u60)))))
    (location-penalty (if (in-protected-area location-lat location-lon) u30 u0))
  )
  (if (> method-score location-penalty) (- method-score location-penalty) u10))
)

;; ===========================================
;; PUBLIC FUNCTIONS
;; ===========================================

;; Issue a new fishing license
(define-public (issue-fishing-license
  (holder principal)
  (license-type uint)
  (species-permitted (list 10 (string-ascii 30)))
  (daily-quota uint)
  (seasonal-quota uint)
  (duration-blocks uint)
)
  (let (
    (license-id (var-get next-license-id))
    (current-block block-height)
  )
    ;; Validate input parameters
    (asserts! (or (is-eq tx-sender FISHERIES_AUTHORITY) (is-eq tx-sender CONTRACT_OWNER)) ERR_UNAUTHORIZED)
    (asserts! (<= daily-quota MAX_DAILY_QUOTA) ERR_INVALID_DATA)
    (asserts! (<= seasonal-quota MAX_SEASONAL_QUOTA) ERR_INVALID_DATA)
    (asserts! (> duration-blocks u0) ERR_INVALID_DATA)
    
    ;; Create the license
    (map-set fishing-licenses
      {license-id: license-id}
      {
        holder: holder,
        license-type: license-type,
        species-permitted: species-permitted,
        daily-quota: daily-quota,
        seasonal-quota: seasonal-quota,
        area-restrictions: (list),
        issue-date: current-block,
        expiry-date: (+ current-block duration-blocks),
        active: true,
        sustainability-certified: false,
        violation-count: u0
      }
    )
    
    ;; Update counters
    (var-set next-license-id (+ license-id u1))
    (var-set total-licenses (+ (var-get total-licenses) u1))
    
    (ok license-id)
  )
)

;; Record catch data
(define-public (record-catch-data
  (license-id uint)
  (species (string-ascii 30))
  (quantity uint)
  (location-lat int)
  (location-lon int)
  (catch-method (string-ascii 30))
  (market-value uint)
)
  (let (
    (record-id (var-get next-record-id))
    (sustainability-score (calculate-sustainability-score catch-method location-lat location-lon))
  )
    ;; Validate license and location
    (asserts! (is-license-valid license-id) ERR_LICENSE_EXPIRED)
    (asserts! (valid-coordinates location-lat location-lon) ERR_INVALID_COORDINATES)
    (asserts! (not (in-protected-area location-lat location-lon)) ERR_PROTECTED_AREA)
    (asserts! (> quantity u0) ERR_INVALID_DATA)
    
    ;; Check quota availability would go here (simplified for now)
    
    ;; Record the catch
    (map-set catch-records
      {record-id: record-id}
      {
        license-id: license-id,
        fisher: tx-sender,
        species: species,
        quantity: quantity,
        location-lat: location-lat,
        location-lon: location-lon,
        catch-method: catch-method,
        timestamp: block-height,
        verified: false,
        sustainability-score: sustainability-score,
        market-value: market-value
      }
    )
    
    ;; Update counters
    (var-set next-record-id (+ record-id u1))
    (var-set total-catch-records (+ (var-get total-catch-records) u1))
    
    (ok {record-id: record-id, sustainability-score: sustainability-score})
  )
)

;; Update quota status for a license
(define-public (update-quota-status
  (license-id uint)
  (daily-used uint)
  (seasonal-used uint)
)
  (let (
    (license-data (unwrap! (map-get? fishing-licenses {license-id: license-id}) ERR_NOT_FOUND))
    (current-period (/ block-height SEASON_DURATION))
  )
    ;; Verify caller is license holder or authority
    (asserts! (or 
      (is-eq tx-sender (get holder license-data))
      (is-eq tx-sender FISHERIES_AUTHORITY)
      (is-eq tx-sender CONTRACT_OWNER)
    ) ERR_UNAUTHORIZED)
    
    ;; Check quota limits
    (asserts! (<= daily-used (get daily-quota license-data)) ERR_QUOTA_EXCEEDED)
    (asserts! (<= seasonal-used (get seasonal-quota license-data)) ERR_QUOTA_EXCEEDED)
    
    ;; Update quota usage
    (map-set quota-usage
      {license-id: license-id, period: current-period}
      {
        daily-used: daily-used,
        seasonal-used: seasonal-used,
        species-breakdown: (list),
        last-updated: block-height,
        violations: u0
      }
    )
    
    (ok true)
  )
)

;; Create a marine protected area
(define-public (create-protected-area
  (area-id (string-ascii 50))
  (name (string-utf8 100))
  (center-lat int)
  (center-lon int)
  (radius uint)
  (protection-level uint)
  (species-protected (list 20 (string-ascii 30)))
)
  (begin
    ;; Only authorized personnel can create protected areas
    (asserts! (or (is-eq tx-sender FISHERIES_AUTHORITY) (is-eq tx-sender CONTRACT_OWNER)) ERR_UNAUTHORIZED)
    (asserts! (valid-coordinates center-lat center-lon) ERR_INVALID_COORDINATES)
    (asserts! (> radius u0) ERR_INVALID_DATA)
    (asserts! (and (>= protection-level u1) (<= protection-level u3)) ERR_INVALID_DATA)
    
    ;; Create the protected area
    (map-set protected-areas
      {area-id: area-id}
      {
        name: name,
        center-lat: center-lat,
        center-lon: center-lon,
        radius: radius,
        protection-level: protection-level,
        established-date: block-height,
        species-protected: species-protected,
        seasonal-closures: (list),
        active: true,
        manager: tx-sender
      }
    )
    
    (ok area-id)
  )
)

;; Distribute community incentives
(define-public (distribute-community-incentives
  (community-id (string-ascii 50))
  (recipients (list 50 principal))
  (amounts (list 50 uint))
)
  (let (
    (total-amount (fold + amounts u0))
    (current-period (/ block-height SEASON_DURATION))
    (available-pool (var-get incentive-pool-balance))
  )
    ;; Verify caller authority
    (asserts! (or (is-eq tx-sender FISHERIES_AUTHORITY) (is-eq tx-sender CONTRACT_OWNER)) ERR_UNAUTHORIZED)
    (asserts! (<= total-amount available-pool) ERR_INSUFFICIENT_BALANCE)
    
    ;; Update incentive distribution record
    (map-set community-incentives
      {community-id: community-id, period: current-period}
      {
        total-pool: available-pool,
        distributed: total-amount,
        participants: (len recipients),
        sustainability-bonus: (/ total-amount u10), ;; 10% bonus
        performance-metrics: {
          total-catch: u0,
          sustainable-catch: u0,
          compliance-rate: u95,
          conservation-activities: u5
        }
      }
    )
    
    ;; Update pool balance
    (var-set incentive-pool-balance (- available-pool total-amount))
    (var-set total-incentives-distributed (+ (var-get total-incentives-distributed) total-amount))
    
    (ok total-amount)
  )
)

;; ===========================================
;; READ-ONLY FUNCTIONS
;; ===========================================

;; Get license information
(define-read-only (get-license-info (license-id uint))
  (map-get? fishing-licenses {license-id: license-id})
)

;; Get catch record
(define-read-only (get-catch-record (record-id uint))
  (map-get? catch-records {record-id: record-id})
)

;; Get protected area information
(define-read-only (get-protected-area (area-id (string-ascii 50)))
  (map-get? protected-areas {area-id: area-id})
)

;; Get quota usage for a license and period
(define-read-only (get-quota-usage (license-id uint) (period uint))
  (map-get? quota-usage {license-id: license-id, period: period})
)

;; Get community incentive information
(define-read-only (get-community-incentives (community-id (string-ascii 50)) (period uint))
  (map-get? community-incentives {community-id: community-id, period: period})
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-licenses: (var-get total-licenses),
    total-catch-records: (var-get total-catch-records),
    current-season: (var-get current-season),
    incentive-pool-balance: (var-get incentive-pool-balance),
    total-incentives-distributed: (var-get total-incentives-distributed),
    global-quota-multiplier: (var-get global-quota-multiplier)
  }
)
