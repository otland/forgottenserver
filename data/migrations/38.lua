function onUpdateDatabase()
	print("> Updating database to version 39 (blessing charges and history)")

	db.query([[
		CREATE TABLE IF NOT EXISTS `player_blessings` (
			`player_id` int NOT NULL,
			`blessing` tinyint unsigned NOT NULL,
			`charges` tinyint unsigned NOT NULL DEFAULT '1',
			PRIMARY KEY (`player_id`,`blessing`),
			FOREIGN KEY (`player_id`) REFERENCES `players`(`id`) ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARACTER SET=utf8;
	]])

	db.query([[
		CREATE TABLE IF NOT EXISTS `player_blessings_history` (
			`id` int NOT NULL AUTO_INCREMENT,
			`player_id` int NOT NULL,
			`time` bigint NOT NULL,
			`loss` tinyint NOT NULL DEFAULT '0',
			`message` varchar(255) NOT NULL,
			PRIMARY KEY (`id`),
			KEY `player_id` (`player_id`, `time`),
			FOREIGN KEY (`player_id`) REFERENCES `players`(`id`) ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARACTER SET=utf8;
	]])

	-- each bit of the old column was a blessing, with one charge
	for blessing, bit in ipairs({1, 2, 4, 8, 16, 32}) do
		db.query(string.format(
			"INSERT IGNORE INTO `player_blessings` (`player_id`, `blessing`, `charges`) SELECT `id`, %d, 1 FROM `players` WHERE `blessings` & %d != 0",
			blessing, bit))
	end

	db.query("ALTER TABLE `players` DROP COLUMN `blessings`")
	return true
end
