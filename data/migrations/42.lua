function onUpdateDatabase()
	print("> Updating database to version 43 (loyalty points)")
	db.query("ALTER TABLE `accounts` ADD COLUMN `loyalty_points` int unsigned NOT NULL DEFAULT '0' AFTER `premium_ends_at`")
	return true
end
