-- mod-forever-journal, Tofu Worldview fork (Collections C8): trophy slots. One row per account and item: the item (a toy, tabard or shirt) put in the Journal's slot. The item keeps its item_instance row with owner_guid 0 (JournalTofuCollectTrophy.cpp).
CREATE TABLE IF NOT EXISTS `mod_forever_journal_tofu_collections_trophy` (
  `account` INT UNSIGNED NOT NULL,
  `item` INT UNSIGNED NOT NULL COMMENT 'item_template entry',
  `item_guid` INT UNSIGNED NOT NULL COMMENT 'item_instance.guid',
  `depositor` INT UNSIGNED NOT NULL COMMENT 'characters.guid of the character that put it in',
  `depositor_name` VARCHAR(12) NOT NULL DEFAULT '',
  `deposited` INT UNSIGNED NOT NULL DEFAULT 0,
  PRIMARY KEY (`account`, `item`),
  UNIQUE KEY `item_guid` (`item_guid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
