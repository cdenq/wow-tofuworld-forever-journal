-- mod-forever-journal, Tofu Worldview fork: the Journal stable (acore_characters). This file drops nothing, because the tables hold players' pets that exist nowhere else.
-- Take every pet out in game first. When this returns no row, the two tables may be dropped by hand: mod_forever_journal_tofu_stable_spell, then mod_forever_journal_tofu_stable_pet.
SELECT `owner`, `name`, `entry`, `level` FROM `mod_forever_journal_tofu_stable_pet`;
