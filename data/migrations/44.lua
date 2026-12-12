function onUpdateDatabase()
	print("> Updating database to version 45 (store)")
	db.query("ALTER TABLE `accounts` ADD `coins` int unsigned NOT NULL DEFAULT '0' AFTER `loyalty_points`")
	db.query([[
		CREATE TABLE IF NOT EXISTS `store_history` (
			`id` int NOT NULL AUTO_INCREMENT,
			`account_id` int NOT NULL,
			`mode` tinyint unsigned NOT NULL DEFAULT '0',
			`description` varchar(255) NOT NULL,
			`coin_amount` int NOT NULL,
			`time` bigint unsigned NOT NULL,
			PRIMARY KEY (`id`),
			KEY `account_id` (`account_id`),
			FOREIGN KEY (`account_id`) REFERENCES `accounts`(`id`) ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARACTER SET=utf8;
	]])
	return true
end
