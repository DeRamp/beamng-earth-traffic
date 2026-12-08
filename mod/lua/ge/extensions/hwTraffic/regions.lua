-- hwTraffic regions: which country and world region the player is in, from BeamNG.Earth's lat / lon (2026-12-07,
-- regional car pools). Coarse boxes: good to a border region, which is all the pool needs (the cars on a road near a
-- border are a mix anyway). Smaller countries are tested first, so a box that covers a neighbour's corner loses to
-- the neighbour's own box. A loaded data pack names its country exactly (M.fromPack) and wins over the boxes.
local M = {}

-- region codes and the words a vehicle group's name or tags may use for them (lower case, matched as whole words)
M.REGIONS = {
  NA = { 'na', 'us', 'usa', 'usdm', 'america', 'american', 'north america', 'united states', 'canada' },
  EU = { 'eu', 'eudm', 'europe', 'european' },
  JP = { 'jp', 'jdm', 'japan', 'japanese' },
  OC = { 'oc', 'au', 'aus', 'audm', 'oceania', 'australia', 'australian', 'nz', 'new zealand' },
  KR = { 'kr', 'korea', 'korean' },
  CN = { 'cn', 'china', 'chinese' },
  LA = { 'latam', 'latin america', 'south america', 'mexico', 'brazil', 'br', 'mx' },
  ME = { 'middle east', 'gcc', 'gulf' },
  RU = { 'ru', 'russia', 'cis', 'russian' },
  IN = { 'india', 'indian' },
  SEA = { 'sea', 'asia', 'southeast asia', 'asean', 'thailand', 'indonesia', 'philippines', 'malaysia' },
  AF = { 'af', 'africa', 'african', 'south africa', 'za' },
}
-- when a region has no group of its own, the next one to try (Aidan's drives are on Earth: a pack may only have
-- US / EU / JP sets)
M.FALLBACK = { OC = 'EU', KR = 'JP', CN = 'JP', SEA = 'JP', IN = 'JP', LA = 'NA', ME = 'EU', RU = 'EU', AF = 'EU' }

-- { iso2, name, region, latMin, lonMin, latMax, lonMax }; sorted by area at load
M.COUNTRIES = {
  { 'US', 'United States', 'NA', 24.4, -125.0, 49.4, -66.9 },
  { 'US', 'Alaska', 'NA', 51.0, -170.0, 71.5, -129.9 },
  { 'US', 'Hawaii', 'NA', 18.8, -160.5, 22.4, -154.6 },
  { 'CA', 'Canada', 'NA', 41.6, -141.0, 83.2, -52.5 },
  { 'MX', 'Mexico', 'LA', 14.5, -118.5, 32.7, -86.7 },
  { 'GB', 'United Kingdom', 'EU', 49.9, -8.7, 60.9, 1.8 },
  { 'IE', 'Ireland', 'EU', 51.4, -10.5, 55.4, -6.0 },
  { 'FR', 'France', 'EU', 42.3, -4.8, 51.1, 8.2 },
  { 'DE', 'Germany', 'EU', 47.3, 5.9, 55.1, 15.0 },
  { 'NL', 'Netherlands', 'EU', 50.8, 3.4, 53.6, 7.2 },
  { 'BE', 'Belgium', 'EU', 49.5, 2.5, 51.5, 6.4 },
  { 'LU', 'Luxembourg', 'EU', 49.4, 5.7, 50.2, 6.5 },
  { 'CH', 'Switzerland', 'EU', 45.8, 6.0, 47.8, 10.5 },
  { 'AT', 'Austria', 'EU', 46.4, 9.5, 49.0, 17.2 },
  { 'IT', 'Italy', 'EU', 36.6, 6.6, 47.1, 18.5 },
  { 'ES', 'Spain', 'EU', 36.0, -9.3, 43.8, 3.3 },
  { 'PT', 'Portugal', 'EU', 36.9, -9.5, 42.2, -6.2 },
  { 'DK', 'Denmark', 'EU', 54.6, 8.0, 57.8, 12.7 },
  { 'NO', 'Norway', 'EU', 57.9, 4.6, 71.2, 31.1 },
  { 'SE', 'Sweden', 'EU', 55.3, 11.1, 69.1, 24.2 },
  { 'FI', 'Finland', 'EU', 59.8, 20.5, 70.1, 31.6 },
  { 'PL', 'Poland', 'EU', 49.0, 14.1, 54.9, 24.2 },
  { 'CZ', 'Czechia', 'EU', 48.5, 12.1, 51.1, 18.9 },
  { 'SK', 'Slovakia', 'EU', 47.7, 16.8, 49.6, 22.6 },
  { 'HU', 'Hungary', 'EU', 45.7, 16.1, 48.6, 22.9 },
  { 'SI', 'Slovenia', 'EU', 45.4, 13.4, 46.9, 16.6 },
  { 'HR', 'Croatia', 'EU', 42.4, 13.5, 46.6, 19.5 },
  { 'RO', 'Romania', 'EU', 43.6, 20.2, 48.3, 29.7 },
  { 'BG', 'Bulgaria', 'EU', 41.2, 22.4, 44.2, 28.6 },
  { 'GR', 'Greece', 'EU', 34.8, 19.4, 41.8, 28.3 },
  { 'RS', 'Serbia', 'EU', 42.2, 18.8, 46.2, 23.0 },
  { 'BA', 'Bosnia', 'EU', 42.6, 15.7, 45.3, 19.6 },
  { 'EE', 'Estonia', 'EU', 57.5, 21.8, 59.7, 28.2 },
  { 'LV', 'Latvia', 'EU', 55.7, 21.0, 58.1, 28.2 },
  { 'LT', 'Lithuania', 'EU', 53.9, 21.0, 56.5, 26.8 },
  { 'IS', 'Iceland', 'EU', 63.3, -24.5, 66.6, -13.5 },
  { 'UA', 'Ukraine', 'EU', 44.4, 22.1, 52.4, 40.2 },
  { 'BY', 'Belarus', 'RU', 51.3, 23.2, 56.2, 32.8 },
  { 'TR', 'Turkey', 'EU', 35.8, 26.0, 42.1, 44.8 },
  { 'RU', 'Russia', 'RU', 41.2, 27.0, 77.7, 180.0 },
  { 'JP', 'Japan', 'JP', 24.0, 122.9, 45.6, 145.8 },
  { 'KR', 'South Korea', 'KR', 33.1, 124.6, 38.6, 131.9 },
  { 'TW', 'Taiwan', 'CN', 21.9, 120.0, 25.3, 122.0 },
  { 'CN', 'China', 'CN', 18.2, 73.5, 53.6, 134.8 },
  { 'IN', 'India', 'IN', 6.7, 68.1, 35.5, 97.4 },
  { 'TH', 'Thailand', 'SEA', 5.6, 97.3, 20.5, 105.6 },
  { 'MY', 'Malaysia', 'SEA', 0.9, 99.6, 7.4, 119.3 },
  { 'ID', 'Indonesia', 'SEA', -11.0, 95.0, 6.1, 141.0 },
  { 'PH', 'Philippines', 'SEA', 4.6, 116.9, 21.1, 126.6 },
  { 'AU', 'Australia', 'OC', -43.7, 112.9, -10.6, 153.7 },
  { 'NZ', 'New Zealand', 'OC', -47.3, 166.4, -34.4, 178.6 },
  { 'BR', 'Brazil', 'LA', -33.8, -74.0, 5.3, -34.8 },
  { 'AR', 'Argentina', 'LA', -55.1, -73.6, -21.8, -53.6 },
  { 'CL', 'Chile', 'LA', -56.0, -75.7, -17.5, -66.4 },
  { 'ZA', 'South Africa', 'AF', -34.9, 16.4, -22.1, 32.9 },
  { 'AE', 'United Arab Emirates', 'ME', 22.6, 51.5, 26.1, 56.4 },
  { 'SA', 'Saudi Arabia', 'ME', 16.3, 34.5, 32.2, 55.7 },
}
local function area(c) return (c[6] - c[4]) * (c[7] - c[5]) end
table.sort(M.COUNTRIES, function(a, b) return area(a) < area(b) end)

-- the region of a country code, or nil
function M.regionOf(iso2)
  for _, c in ipairs(M.COUNTRIES) do if c[1] == iso2 then return c[3] end end
  return nil
end

-- lat, lon -> iso2, region (nil, nil when in no box: open sea, or a country not listed)
function M.at(lat, lon)
  if not lat or not lon then return nil, nil end
  for _, c in ipairs(M.COUNTRIES) do
    if lat >= c[4] and lat <= c[6] and lon >= c[5] and lon <= c[7] then return c[1], c[3] end
  end
  return nil, nil
end

-- a data pack key (US state 'WA', 'GB', 'DEU', 'AU-NSW', 'NZ', 'FI', 'CAN-QC') -> iso2, region
M.PACK = { GB = 'GB', DEU = 'DE', NZ = 'NZ', FI = 'FI' }
function M.fromPack(key)
  if type(key) ~= 'string' or key == '' then return nil, nil end
  local k = key:upper()
  local iso = M.PACK[k]
  if not iso then
    if k:sub(1, 3) == 'CAN' then iso = 'CA'
    elseif k:sub(1, 3) == 'AU-' then iso = 'AU'
    elseif #k == 2 then iso = 'US' end     -- the 51 US packs are keyed by state
  end
  if not iso then return nil, nil end
  return iso, M.regionOf(iso)
end

-- a model's Country (info.json, a name such as 'Germany', 'United States', 'Japan') -> region, or nil
M.COUNTRY_NAMES = { usa = 'NA', ['united states of america'] = 'NA', america = 'NA', uk = 'EU', britain = 'EU',
  ['great britain'] = 'EU', england = 'EU', czech = 'EU', ['czech republic'] = 'EU', korea = 'KR', holland = 'EU',
  ussr = 'RU', ['soviet union'] = 'RU', ['east germany'] = 'EU', ['west germany'] = 'EU', yugoslavia = 'EU',
  ['bosnia and herzegovina'] = 'EU', ['south korea'] = 'KR' }
function M.countryRegion(name)
  if type(name) ~= 'string' or name == '' then return nil end
  local n = name:lower():gsub('^%s+', ''):gsub('%s+$', '')
  if M.COUNTRY_NAMES[n] then return M.COUNTRY_NAMES[n] end
  for _, c in ipairs(M.COUNTRIES) do if c[2]:lower() == n then return c[3] end end
  return nil
end

-- does text (a group name, a tag) name region r (or country iso2)? Whole words only: 'us' must not match 'bus'.
local function words(s)
  local out = ' ' .. tostring(s or ''):lower():gsub('[^%w]+', ' ') .. ' '
  return out
end
function M.names(text, r, iso2)
  local w = words(text)
  if iso2 and w:find(' ' .. iso2:lower() .. ' ', 1, true) then return true end
  for _, a in ipairs(M.REGIONS[r] or {}) do
    if w:find(' ' .. a .. ' ', 1, true) then return true end
  end
  return false
end

-- which region a group (name + tags) is for, or nil: the first region any of its words names
function M.regionOfText(text)
  local order = { 'JP', 'EU', 'NA', 'OC', 'KR', 'CN', 'LA', 'ME', 'RU', 'IN', 'SEA', 'AF' }
  for _, r in ipairs(order) do if M.names(text, r) then return r end end
  return nil
end

return M
