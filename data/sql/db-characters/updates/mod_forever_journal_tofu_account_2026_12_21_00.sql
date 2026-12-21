-- mod-forever-journal, Tofu Worldview fork: the shared record of what each character has done that the core does not keep, for every tracker without a table of its own (src/JournalAccount.h, Record and RecordBest). One row per character, kind, and id, whatever the faction; account and faction progress are worked out from the characters when read.

CREATE TABLE IF NOT EXISTS `mod_forever_journal_tofu_account_record` (
  `guid` INT UNSIGNED NOT NULL COMMENT 'character',
  `kind` TINYINT UNSIGNED NOT NULL COMMENT 'Journal::Account::Kind, KIND_RECORD_FIRST on',
  `id` INT UNSIGNED NOT NULL COMMENT 'entry, as the kind defines it',
  `count` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'times done, or the best value',
  `first` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'unix time of the first',
  `last` INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'unix time of the last, or when the best value was reached',
  PRIMARY KEY (`guid`, `kind`, `id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='mod-forever-journal: shared progress records per character';
