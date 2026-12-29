-- Ends house auctions and carries out moving out and house transfers when their time comes.
local startup = GlobalEvent("HouseAuctionStartup")

function startup.onStartup()
	HouseAuction.addMissingHouses()
	HouseAuction.process()
	return true
end

startup:register()

local interval = GlobalEvent("HouseAuctionInterval")

function interval.onThink(interval)
	HouseAuction.process()
	return true
end

interval:interval(60 * 1000)
interval:register()
