function onUpdateDatabase()
	print("> Updating database to version 40 (unjustified kills by day, week and month)")
	db.query([[
		CREATE TABLE IF NOT EXISTS `player_unjustified_kills` (
			`id` int NOT NULL AUTO_INCREMENT,
			`player_id` int NOT NULL,
			`target_id` int NOT NULL,
			`time` bigint NOT NULL,
			`avenged` tinyint NOT NULL DEFAULT '0',
			PRIMARY KEY (`id`),
			KEY `player_id` (`player_id`, `time`),
			KEY `target_id` (`target_id`, `time`),
			FOREIGN KEY (`player_id`) REFERENCES `players`(`id`) ON DELETE CASCADE,
			FOREIGN KEY (`target_id`) REFERENCES `players`(`id`) ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARACTER SET=utf8;
	]])
	return true
end
