function onUpdateDatabase()
	print("> Updating database to version 46 (daily reward)")
	db.query([[
		CREATE TABLE IF NOT EXISTS `daily_reward_history` (
			`id` int NOT NULL AUTO_INCREMENT,
			`player_id` int NOT NULL,
			`streak` smallint unsigned NOT NULL DEFAULT '0',
			`description` varchar(255) NOT NULL,
			`time` bigint unsigned NOT NULL,
			PRIMARY KEY (`id`),
			KEY `player_id` (`player_id`),
			FOREIGN KEY (`player_id`) REFERENCES `players`(`id`) ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARACTER SET=utf8;
	]])
	return true
end
