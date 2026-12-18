-- mod-forever-journal, Tofu Worldview (T2, 2026-12-18): toys and consumables a character has used.
-- One row per character and item, written the first time the character uses it (counting from
-- install). A toy counts as collected for the whole account once any of its characters has used
-- it; a consumable counts as consumed for the character that used it. Rows go with the character.
CREATE TABLE IF NOT EXISTS `mod_forever_journal_tofu_collections_used` (
  `guid` INT UNSIGNED NOT NULL,
  `item` INT UNSIGNED NOT NULL,
  `first_used` INT UNSIGNED NOT NULL DEFAULT 0,
  PRIMARY KEY (`guid`, `item`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='mod-forever-journal (Tofu): toys and consumables used, per character';
