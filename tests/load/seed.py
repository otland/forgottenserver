#!/usr/bin/env python3
"""Prints the SQL that creates the load test accounts, characters and sessions. Usage: seed.py <players>"""
import hashlib
import sys

count = int(sys.argv[1]) if len(sys.argv) > 1 else 1000
print("DELETE FROM `accounts` WHERE `name` LIKE 'loadbot%';")  # characters, items and sessions go with the account
print("DELETE FROM `players_online`;")
VOCATIONS = [(1, 10000, 30000, 80), (2, 10000, 30000, 80), (3, 20000, 10000, 15), (4, 30000, 5000, 9)]
for index in range(1, count + 1):
    vocation, health, mana, magic = VOCATIONS[index % 4]
    account = 100000 + index
    token = hashlib.md5(b"loadbot-%d" % index).hexdigest()
    print("INSERT INTO `accounts` (`id`, `name`, `password`, `type`, `email`, `premium_ends_at`) VALUES "
          "(%d, 'loadbot%04d', '', 1, 'loadbot%04d@example.invalid', 4000000000);" % (account, index, index))
    print("INSERT INTO `players` (`name`, `account_id`, `level`, `vocation`, `health`, `healthmax`, `mana`, `manamax`, "
          "`maglevel`, `cap`, `town_id`, `sex`, `looktype`, `conditions`) VALUES "
          "('Loadbot %04d', %d, 100, %d, %d, %d, %d, %d, %d, 10000, 1, %d, %d, '');"
          % (index, account, vocation, health, health, mana, mana, magic, index % 2, 136 if index % 2 == 0 else 128))
    print("INSERT INTO `sessions` (`token`, `account_id`, `ip`) VALUES (UNHEX('%s'), %d, "
          "UNHEX('00000000000000000000000000000000'));" % (token, account))
