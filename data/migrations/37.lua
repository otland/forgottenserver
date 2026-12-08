function onUpdateDatabase()
	print("> Updating database to version 38 (vipgroups)")

	db.query([[
		CREATE TABLE IF NOT EXISTS `account_vipgroups` (
			`account_id` int NOT NULL,
			`id` tinyint unsigned NOT NULL COMMENT 'id of the group within its account',
			`name` varchar(128) NOT NULL DEFAULT '',
			`editable` tinyint NOT NULL DEFAULT '1',
			PRIMARY KEY (`account_id`, `id`),
			FOREIGN KEY (`account_id`) REFERENCES `accounts` (`id`) ON DELETE CASCADE ON UPDATE CASCADE
		) ENGINE=InnoDB DEFAULT CHARACTER SET=utf8;
	]])

	db.query([[
		CREATE TABLE IF NOT EXISTS `account_vipgroup_entry` (
			`account_id` int NOT NULL,
			`player_id` int NOT NULL,
			`group_id` tinyint unsigned NOT NULL,
			PRIMARY KEY (`account_id`, `player_id`, `group_id`),
			FOREIGN KEY (`account_id`, `group_id`) REFERENCES `account_vipgroups` (`account_id`, `id`) ON DELETE CASCADE ON UPDATE CASCADE,
			FOREIGN KEY (`account_id`, `player_id`) REFERENCES `account_viplist` (`account_id`, `player_id`) ON DELETE CASCADE ON UPDATE CASCADE
		) ENGINE=InnoDB DEFAULT CHARACTER SET=utf8;
	]])

	local resultId = db.storeQuery("SELECT `id` FROM `accounts`")
	if resultId ~= false then
		local values = {}
		repeat
			local accountId = result.getNumber(resultId, "id")
			values[#values + 1] = string.format("(%d, 1, 'Enemies', 0), (%d, 2, 'Friends', 0), (%d, 3, 'Trading Partners', 0)", accountId, accountId, accountId)
		until not result.next(resultId)
		result.free(resultId)

		if #values > 0 then
			db.query("INSERT INTO `account_vipgroups` (`account_id`, `id`, `name`, `editable`) VALUES " .. table.concat(values, ","))
		end
	end

	db.query([[
		CREATE TRIGGER `oncreate_accounts` AFTER INSERT ON `accounts`
		FOR EACH ROW BEGIN
			INSERT INTO `account_vipgroups` (`account_id`, `id`, `name`, `editable`) VALUES (NEW.`id`, 1, 'Enemies', 0);
			INSERT INTO `account_vipgroups` (`account_id`, `id`, `name`, `editable`) VALUES (NEW.`id`, 2, 'Friends', 0);
			INSERT INTO `account_vipgroups` (`account_id`, `id`, `name`, `editable`) VALUES (NEW.`id`, 3, 'Trading Partners', 0);
		END
	]])
	return true
end
