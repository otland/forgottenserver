function onUpdateDatabase()
	print("> Updating database to version 40 (unjustified kills by day, week and month)")
	-- the same columns as player_kills in Canary, so that the kills can be moved between the two
	db.query([[
		CREATE TABLE IF NOT EXISTS `player_kills` (
			`player_id` int NOT NULL,
			`time` bigint unsigned NOT NULL DEFAULT '0',
			`target` int NOT NULL,
			`unavenged` tinyint(1) NOT NULL DEFAULT '0',
			KEY `player_id` (`player_id`, `time`),
			KEY `target` (`target`, `time`),
			FOREIGN KEY (`player_id`) REFERENCES `players`(`id`) ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARACTER SET=utf8;
	]])
	return true
end
