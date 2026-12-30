function onUpdateDatabase()
	print("> Updating database to version 46 (exaltation forge history)")
	db.query([[
		CREATE TABLE IF NOT EXISTS `forge_history` (
			`id` int unsigned NOT NULL AUTO_INCREMENT,
			`player_id` int NOT NULL,
			`action` tinyint unsigned NOT NULL,
			`description` text NOT NULL,
			`success` tinyint NOT NULL DEFAULT '0',
			`bonus` tinyint unsigned NOT NULL DEFAULT '0',
			`done_at` bigint NOT NULL,
			PRIMARY KEY (`id`),
			KEY `player_id` (`player_id`),
			FOREIGN KEY (`player_id`) REFERENCES `players` (`id`) ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARACTER SET=utf8;
	]])
	return true
end
