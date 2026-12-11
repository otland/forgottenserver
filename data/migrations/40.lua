function onUpdateDatabase()
	print("> Updating database to version 41 (supply stash)")
	-- the same columns as player_stash in Canary
	db.query([[
		CREATE TABLE IF NOT EXISTS `player_stash` (
			`player_id` int NOT NULL,
			`item_id` int NOT NULL,
			`item_count` int NOT NULL,
			PRIMARY KEY (`player_id`,`item_id`),
			FOREIGN KEY (`player_id`) REFERENCES `players`(`id`) ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARACTER SET=utf8;
	]])
	return true
end
