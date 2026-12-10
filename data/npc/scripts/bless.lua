local keywordHandler = KeywordHandler:new()
local npcHandler = NpcHandler:new(keywordHandler)
NpcSystem.parseParameters(npcHandler)

function onCreatureAppear(cid)				npcHandler:onCreatureAppear(cid)			end
function onCreatureDisappear(cid)			npcHandler:onCreatureDisappear(cid)			end
function onCreatureSay(cid, type, msg)		npcHandler:onCreatureSay(cid, type, msg)	end
function onThink()							npcHandler:onThink()						end

local blessings = {
	{keywords = {'first bless', 'spiritual shielding'}, bless = BLESSING_SPIRITUAL_SHIELDING},
	{keywords = {'second bless', 'embrace of tibia'}, bless = BLESSING_EMBRACE_OF_TIBIA},
	{keywords = {'third bless', 'fire of the suns'}, bless = BLESSING_FIRE_OF_THE_SUNS},
	{keywords = {'fourth bless', 'spark of the phoenix'}, bless = BLESSING_SPARK_OF_THE_PHOENIX},
	{keywords = {'fifth bless', 'wisdom of solitude'}, bless = BLESSING_WISDOM_OF_SOLITUDE},
	{keywords = {'twist of fate'}, bless = BLESSING_TWIST_OF_FATE},
	{keywords = {'heart of the mountain'}, bless = BLESSING_HEART_OF_THE_MOUNTAIN},
	{keywords = {'blood of the mountain'}, bless = BLESSING_BLOOD_OF_THE_MOUNTAIN},
	{keywords = {'all bless'}, bless = "all", text = 'Do you want to buy all the regular blessings you are missing for |TOTALCOST| gold?'},
}

for _, offer in ipairs(blessings) do
	local text = offer.text or string.format('Do you want to buy the %s for |TOTALCOST| gold?', Blessings.getName(offer.bless))
	for _, keyword in ipairs(offer.keywords) do
		local node = keywordHandler:addKeyword({keyword}, StdModule.blessOffer, {npcHandler = npcHandler, onlyFocus = true, bless = offer.bless, text = text})
		node:addChildKeyword({'yes'}, StdModule.bless, {npcHandler = npcHandler, bless = offer.bless, premium = true})
		node:addChildKeyword({'no'}, StdModule.say, {npcHandler = npcHandler, onlyFocus = true, reset = true, text = 'Too expensive, eh?'})
	end
end

npcHandler:addModule(FocusModule:new())
