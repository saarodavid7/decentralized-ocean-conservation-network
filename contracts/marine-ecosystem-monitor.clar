;; Marine Ecosystem Monitor Contract
;; Tracks ocean health metrics including water quality, marine biodiversity, 
;; pollution levels, and ecosystem changes using IoT sensors and satellite data,
;; while coordinating scientific research and conservation efforts.

;; ===========================================
;; CONSTANTS
;; ===========================================

;; Error codes
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_INVALID_DATA (err u102))
(define-constant ERR_ALREADY_EXISTS (err u103))
(define-constant ERR_INVALID_COORDINATES (err u104))
(define-constant ERR_SENSOR_INACTIVE (err u105))
(define-constant ERR_DATA_TOO_OLD (err u106))

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; Maximum allowed values for validation
(define-constant MAX_TEMPERATURE u5000) ;; 50.00C in hundredths
(define-constant MAX_PH_VALUE u1400) ;; pH 14.00 in hundredths
(define-constant MAX_OXYGEN_LEVEL u2000) ;; 20.00 mg/L in hundredths
(define-constant MAX_POLLUTION_LEVEL u1000) ;; Maximum pollution index
(define-constant MAX_BIODIVERSITY_INDEX u10000) ;; Maximum biodiversity score

;; Time constants
(define-constant SECONDS_IN_DAY u86400)
(define-constant MAX_DATA_AGE (* SECONDS_IN_DAY u7)) ;; 7 days

;; ===========================================
;; DATA STRUCTURES
;; ===========================================

;; Research station registration
(define-map research-stations 
  { station-id: (string-ascii 50) }
  {
    name: (string-utf8 100),
    latitude: int,
    longitude: int,
    operator: principal,
    active: bool,
    registration-height: uint,
    last-update: uint
  }
)

;; Ecosystem monitoring data points
(define-map ecosystem-data
  { station-id: (string-ascii 50), timestamp: uint }
  {
    water-temperature: uint, ;; in hundredths of degrees Celsius
    ph-level: uint, ;; pH value in hundredths
    dissolved-oxygen: uint, ;; mg/L in hundredths
    salinity: uint, ;; parts per thousand
    turbidity: uint, ;; NTU (Nephelometric Turbidity Units)
    pollution-level: uint, ;; pollution index 0-1000
    biodiversity-index: uint, ;; calculated biodiversity score
    recorded-by: principal,
    validated: bool,
    validation-count: uint
  }
)

;; Sensor readings for validation
(define-map sensor-readings
  { sensor-id: (string-ascii 50), reading-id: uint }
  {
    station-id: (string-ascii 50),
    sensor-type: (string-ascii 20),
    raw-value: uint,
    processed-value: uint,
    quality-score: uint, ;; 0-100
    timestamp: uint,
    validator: (optional principal)
  }
)

;; Regional health metrics aggregation
(define-map regional-metrics
  { region-id: (string-ascii 30), period: uint }
  {
    avg-temperature: uint,
    avg-ph: uint,
    avg-oxygen: uint,
    avg-pollution: uint,
    avg-biodiversity: uint,
    data-points: uint,
    last-updated: uint,
    trend-score: int ;; positive = improving, negative = degrading
  }
)

;; Pollution tracking records
(define-map pollution-records
  { record-id: uint }
  {
    location-lat: int,
    location-lon: int,
    pollution-type: (string-ascii 30),
    severity: uint, ;; 1-10 scale
    source: (string-utf8 200),
    reported-by: principal,
    timestamp: uint,
    verified: bool,
    cleanup-status: (string-ascii 20)
  }
)

;; ===========================================
;; DATA VARIABLES
;; ===========================================

;; Counters
(define-data-var next-reading-id uint u1)
(define-data-var next-pollution-record-id uint u1)
(define-data-var total-stations uint u0)
(define-data-var total-data-points uint u0)

;; Validation thresholds
(define-data-var min-validation-score uint u70)
(define-data-var required-validators uint u3)

;; ===========================================
;; PRIVATE FUNCTIONS
;; ===========================================

;; Validate coordinate ranges
(define-private (valid-coordinates (lat int) (lon int))
  (and 
    (and (>= lat -9000000) (<= lat 9000000)) ;; -90 to 90 degrees * 100000
    (and (>= lon -18000000) (<= lon 18000000)) ;; -180 to 180 degrees * 100000
  )
)

;; Check if station is active
(define-private (is-station-active (station-id (string-ascii 50)))
  (match (map-get? research-stations {station-id: station-id})
    station (get active station)
    false
  )
)

;; Validate sensor reading quality
(define-private (validate-reading-quality (sensor-type (string-ascii 20)) (value uint))
  (if (is-eq sensor-type "temperature")
    (<= value MAX_TEMPERATURE)
    (if (is-eq sensor-type "ph")
      (<= value MAX_PH_VALUE)
      (if (is-eq sensor-type "oxygen")
        (<= value MAX_OXYGEN_LEVEL)
        true ;; Default validation for other sensor types
      )
    )
  )
)

;; Calculate biodiversity index based on multiple factors
(define-private (calculate-biodiversity-index (temperature uint) (ph uint) (oxygen uint) (pollution uint))
  (let (
    (temp-score (if (and (>= temperature u1500) (<= temperature u2500)) u25 u10))
    (ph-score (if (and (>= ph u750) (<= ph u850)) u25 u10))
    (oxygen-score (if (>= oxygen u600) u25 u10))
    (pollution-penalty (/ pollution u4))
  )
  (- (+ temp-score ph-score oxygen-score) pollution-penalty))
)

;; ===========================================
;; PUBLIC FUNCTIONS
;; ===========================================

;; Register a new research station
(define-public (register-research-station 
  (station-id (string-ascii 50))
  (name (string-utf8 100))
  (latitude int)
  (longitude int)
)
  (begin
    ;; Validate input parameters
    (asserts! (valid-coordinates latitude longitude) ERR_INVALID_COORDINATES)
    (asserts! (is-none (map-get? research-stations {station-id: station-id})) ERR_ALREADY_EXISTS)
    
    ;; Register the station
    (map-set research-stations
      {station-id: station-id}
      {
        name: name,
        latitude: latitude,
        longitude: longitude,
        operator: tx-sender,
        active: true,
        registration-height: block-height,
        last-update: block-height
      }
    )
    
    ;; Update counter
    (var-set total-stations (+ (var-get total-stations) u1))
    
    (ok station-id)
  )
)

;; Record ecosystem monitoring data
(define-public (record-ecosystem-data
  (station-id (string-ascii 50))
  (water-temperature uint)
  (ph-level uint)
  (dissolved-oxygen uint)
  (salinity uint)
  (turbidity uint)
  (pollution-level uint)
)
  (let (
    (timestamp block-height)
    (biodiversity-index (calculate-biodiversity-index water-temperature ph-level dissolved-oxygen pollution-level))
  )
    ;; Validate station exists and is active
    (asserts! (is-station-active station-id) ERR_SENSOR_INACTIVE)
    
    ;; Validate data ranges
    (asserts! (<= water-temperature MAX_TEMPERATURE) ERR_INVALID_DATA)
    (asserts! (<= ph-level MAX_PH_VALUE) ERR_INVALID_DATA)
    (asserts! (<= dissolved-oxygen MAX_OXYGEN_LEVEL) ERR_INVALID_DATA)
    (asserts! (<= pollution-level MAX_POLLUTION_LEVEL) ERR_INVALID_DATA)
    
    ;; Store ecosystem data
    (map-set ecosystem-data
      {station-id: station-id, timestamp: timestamp}
      {
        water-temperature: water-temperature,
        ph-level: ph-level,
        dissolved-oxygen: dissolved-oxygen,
        salinity: salinity,
        turbidity: turbidity,
        pollution-level: pollution-level,
        biodiversity-index: biodiversity-index,
        recorded-by: tx-sender,
        validated: false,
        validation-count: u0
      }
    )
    
    ;; Update counters
    (var-set total-data-points (+ (var-get total-data-points) u1))
    
    (ok {station-id: station-id, timestamp: timestamp, biodiversity-index: biodiversity-index})
  )
)

;; Validate sensor reading
(define-public (validate-sensor-reading 
  (sensor-id (string-ascii 50))
  (reading-id uint)
  (quality-score uint)
)
  (let (
    (reading-key {sensor-id: sensor-id, reading-id: reading-id})
    (current-reading (unwrap! (map-get? sensor-readings reading-key) ERR_NOT_FOUND))
  )
    ;; Ensure quality score is valid (0-100)
    (asserts! (<= quality-score u100) ERR_INVALID_DATA)
    
    ;; Update reading with validation
    (map-set sensor-readings
      reading-key
      (merge current-reading {
        quality-score: quality-score,
        validator: (some tx-sender)
      })
    )
    
    (ok true)
  )
)

;; Get health metrics for a region
(define-read-only (get-health-metrics (region-id (string-ascii 30)) (period uint))
  (map-get? regional-metrics {region-id: region-id, period: period})
)

;; Get ecosystem data for a station
(define-read-only (get-ecosystem-data (station-id (string-ascii 50)) (timestamp uint))
  (map-get? ecosystem-data {station-id: station-id, timestamp: timestamp})
)

;; Get station information
(define-read-only (get-station-info (station-id (string-ascii 50)))
  (map-get? research-stations {station-id: station-id})
)

;; Update pollution levels for tracking
(define-public (update-pollution-levels
  (location-lat int)
  (location-lon int)
  (pollution-type (string-ascii 30))
  (severity uint)
  (source (string-utf8 200))
)
  (let (
    (record-id (var-get next-pollution-record-id))
  )
    ;; Validate coordinates
    (asserts! (valid-coordinates location-lat location-lon) ERR_INVALID_COORDINATES)
    
    ;; Validate severity (1-10 scale)
    (asserts! (and (>= severity u1) (<= severity u10)) ERR_INVALID_DATA)
    
    ;; Store pollution record
    (map-set pollution-records
      {record-id: record-id}
      {
        location-lat: location-lat,
        location-lon: location-lon,
        pollution-type: pollution-type,
        severity: severity,
        source: source,
        reported-by: tx-sender,
        timestamp: block-height,
        verified: false,
        cleanup-status: "reported"
      }
    )
    
    ;; Increment counter
    (var-set next-pollution-record-id (+ record-id u1))
    
    (ok record-id)
  )
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-stations: (var-get total-stations),
    total-data-points: (var-get total-data-points),
    next-reading-id: (var-get next-reading-id),
    next-pollution-record-id: (var-get next-pollution-record-id),
    min-validation-score: (var-get min-validation-score)
  }
)
