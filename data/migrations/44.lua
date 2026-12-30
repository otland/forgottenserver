function onUpdateDatabase()
	print("> Updating database to version 45 (moving out of and transferring houses)")
	db.query("ALTER TABLE `houses` ADD `move_out` int unsigned NOT NULL DEFAULT '0', ADD `transfer_to` int NOT NULL DEFAULT '0', ADD `transfer_price` int unsigned NOT NULL DEFAULT '0', ADD `transfer_end` int unsigned NOT NULL DEFAULT '0', ADD `transfer_accepted` tinyint NOT NULL DEFAULT '0'")
	return true
end
