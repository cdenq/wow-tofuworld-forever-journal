-- mod-forever-journal, Tofu Worldview fork: the Gear tab's record of the tier set pieces, PvP set pieces, and legendaries each character has had (src/JournalTofuGear.cpp). Counts from install: an item is recorded when it is stored, bought, equipped, or taken from the mail, and by a scan of the character's items at login, logout, and each time the tab asks.

CREATE TABLE IF NOT EXISTS `mod_forever_journal_tofu_gear_seen` (
  `guid` INT UNSIGNED NOT NULL COMMENT 'character',
  `item` INT UNSIGNED NOT NULL COMMENT 'item_template.entry',
  `first_seen` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'unix time it was first recorded',
  PRIMARY KEY (`guid`, `item`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='mod-forever-journal: Gear tab items each character has had';
