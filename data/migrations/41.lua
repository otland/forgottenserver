function onUpdateDatabase()
	print("> Updating database to version 42 (exiva whitelists)")

	db.query([[
		CREATE TABLE IF NOT EXISTS `player_exiva_whitelist` (
			`player_id` int NOT NULL,
			`guild` tinyint(1) NOT NULL DEFAULT '0',
			`target_id` int NOT NULL,
			PRIMARY KEY (`player_id`,`guild`,`target_id`),
			KEY `target` (`guild`,`target_id`),
			FOREIGN KEY (`player_id`) REFERENCES `players`(`id`) ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARACTER SET=utf8;
	]])
	return true
end
