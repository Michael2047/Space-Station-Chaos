--!strict
-- How often a player may fire one RemoteEvent (Config.RemoteGuard): a token bucket that holds Burst
-- messages and refills at Rate per second, and the count of refused messages that gets a spammer
-- kicked (KickDrops within KickWindowSeconds). Pure logic; the server's RemoteGuard uses it.

export type Bucket = { Tokens: number, At: number }
export type Strikes = { Count: number, Since: number }

local RateLimit = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

function RateLimit.newBucket(cfg: any, now: number): Bucket
	return { Tokens = cfg.Burst, At = now }
end

-- One message at time `now`: true if it may pass (a token is used). Time that goes backwards or is
-- broken gives no tokens back.
function RateLimit.take(bucket: Bucket, now: any, cfg: any): boolean
	if isFinite(now) and now > bucket.At then
		bucket.Tokens = math.min(cfg.Burst, bucket.Tokens + (now - bucket.At) * cfg.Rate)
		bucket.At = now
	end
	if bucket.Tokens >= 1 then
		bucket.Tokens -= 1
		return true
	end
	return false
end

function RateLimit.newStrikes(): Strikes
	return { Count = 0, Since = -math.huge }
end

-- A refused message at time `now`: true once KickDrops of them came within KickWindowSeconds.
function RateLimit.drop(strikes: Strikes, now: number, cfg: any): boolean
	if not isFinite(now) or now - strikes.Since > cfg.KickWindowSeconds then
		strikes.Count = 0
		strikes.Since = if isFinite(now) then now else strikes.Since
	end
	strikes.Count += 1
	return strikes.Count >= cfg.KickDrops
end

return RateLimit
