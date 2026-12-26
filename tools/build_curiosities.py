#!/usr/bin/env python3
"""Tofu Worldview fork: writes what is on the Collections pages Curiosities and Trophy Fish, and the Armory's Showpiece Weapons.

    python tools/build_curiosities.py --items <item_template.sql of the core's data/sql/base/db_world> [--report]

Writes data/sql/db-world/updates/mod_forever_journal_tofu_collections_2026_12_26_01.sql with two tables:
  mod_forever_journal_tofu_collections_curiosity   ItemID, Page (U Curiosities, F Trophy Fish, A Tabards and Shirts), Category
  mod_forever_journal_tofu_gear_item               ItemID, Tier, Sort (a card each in the Armory's group Showpiece Weapons)

An item listed here is on that page alone: the server leaves it out of Toys and Consumables, whose own tables stay as they are. The categories' names, icons, and order are in addon/Journal/CollectionTree.lua. Everything is listed by hand below, name in the SQL's comment; what has no source on this server is hidden by the server, so an item too many does no harm. The tool stops on an ID the core doesn't have, one listed twice, and a worn toy (an entry of Toys that goes in an equipment slot) that is listed nowhere.
"""
import argparse
import os

import build_collection_categories as base

OUT = "mod_forever_journal_tofu_collections_2026_12_26_01.sql"

CURIOSITIES = {
    # speed, charges, falling, and breathing under water
    "movement": "4984 10588 9394 30847 2820 7189 7391 10724 9404 10518 18951 32538 32539 11122 25653 32863 25835 9452 10506 21526 7052 18410",
    "teleport": "28585 40585 40586 44934 44935 45688 45689 45690 45691 48954 48955 48956 48957 51557 51558 51559 51560",
    "disguise": "1973 32782 17142 5387 37254 45850 45851 45852 45853 45854",
    "summon": "4396 10576 16022 12185 38506 14022 14023 13353 17067 49308 49490 20503 20534 21326 21579 46312 12344 32694 32695 32864 34029 40492 40593 40601 49116 49118 49128 29108 29109 32471 10847 12592 49992 50648 50966 51887",
    "figurine": "21748 21756 21758 21760 21763 21769 21777 21784 21789 24124 24125 24126 24127 24128 35693 35694 35700 35702 35703 42341 42395 42413 42418",
    "control": "1404 7506 10720 10726 48945 23835 10716 13379 50741",
    "mana": "14152 11808 19341 30841 4381 18637 4264 6972 7133 7507 7508 7515 9397 11819 15866 19930 19951 19954 20036 23027 34430 43661 50339 50346 13143 26055 23587",
    "ward": "7375 23825 21625 22198 23238 34227 942 7936 4328 4444 5613 17744 18634 18638 18639 19141 23564 23565 28484 28485 46081 46082 46083 46084 46085",
    "gadget": "4397 10577 10587 10645 10727 13382 23762 23763 23836 40895 41121 45631",
    "blast": "744 7734 8348 11905 13171 13213 13515 14134 19336 19949 19953 21891 28767 34429 40354 43660 43663 50259 10696 10697 10698 22783 22784 10455",
    "proc": "810 3854 4090 7717 7954 9477 9608 10623 10627 10761 11608 12528 12796 12797 13198 13393 13953 17073 18202 19323 21134 28441 28442 869 7961 12781 13408 13505",
    "fun": "39769 45176 45061 32972 33047 34008 46735",
    # holiday outfits and what goes with them
    "holiday": "34683 34685 44800 45073 22206 44731 49126 54806 21154 21157 21538 21539 21541 21542 21543 21544 22276 22277 22278 22279 22280 22281 22282 34085 34086 34087 21524 21525 33862 33863 33864 33868 33966 33967 33968 33969 23323 23324 44785 44788 46723 46800 46824 44803 46860 46861 33292 44802 45067 49715 38175",
    "mask": "20391 20392 20561 20562 20563 20564 20565 20566 20567 20568 20569 20570 20571 20572 20573 20574 34000 34001 34002 34003",
    "clothes": "10035 10036 6835 6836 6787 6786 6837 19028 13895 13896 13897 13898 13899 13900 22742 22744 22745 44647 44648 44692 45860 34716 34718 38089 38090 38091 43486 45998 46349 38160 38161 38162 38163 38285 38286 34827 34828 34826",
    # used up: collected once used
    "cosmetic": "38233 46779 46783 38577 38518 37604 38294 38320 6657 6662 8529 33218 5951 44435 40110 44812 34044 44481 44482 44599 44601 45047 49288 49289 37431 37925 38291 38626 43352 43626",
}
FISH = {
    "held": "6292 6294 6295 6309 6310 6311 6363 6364 13882 13883 13884 13885 13886 13887 13901 13902 13903 13904 13905 13906 13914 13915 13916 13917 27516 34484 34486",
    "big": "13876 13877 13878 13879 13880 13907 13908 13909 13910 13911 13912 13913",
    "contest": "19803 19804 19805 19806 19970 19979 50287",
    "gear": "6256 45120 6365 6366 6367 12225 19022 25978 44050 45858 45991 45992 7996 19972 33820 19969 33223",
    "treasure": "6360 19808 44703 19944 19946 19947 34837 45859 8350 34109 45984 27388 6307 34822 27442",
    "coin-gold": "43627 43628 43629 43630 43631 43632 43633 43634 43635 43636 43637 43638 43639 43640 43641",
    "coin-silver": "43643 43644 43675 43676 43677 43678 43679 43680 43681 43682 43683 43684 43685 43686 43687",
    "coin-copper": "43701 43702 43703 43704 43705 43706 43707 43708 43709 43710 43711 43712 43713 43714 43715 43716 43717 43718 43719 43720 43721 43722 43723",
}
# Toys that are tabards or shirts: on the page of the rest of them.
APPEARANCE = {"tabard-event": "28788 46874 52252", "shirt-other": "45037"}

# Weapons and shields worth having for their look, name, or story: not legendary, not part of a set. Versions of one weapon with the same name share a card.
SHOWPIECES = [
    ("Quests and Crafting", "6975 6977 6976 6953 18348 18713 18715 18608 18609 12784 12791 17193 17016 19168 19169 28425 28426 28427 28432 28433 28434 28435 28437 28439 28440 28441 28442 28430 41257 50046 50047 50048 50049"),
    ("Classic Dungeons and World", "5191 5197 5198 5194 7230 1292 6633 6687 7717 6802 7721 7723 7713 7714 1982 9425 1482 1935 6660 9378 809 812 873 870 871 647 1728 2164 2243 2244 2291 2801 1168 1169 6622 9423 9477 8190 11684 11931 12583 12590 12592 13348 13505 13937 14555 17719 18534 10847"),
    ("Classic Raids", "17068 17071 17075 17076 17103 17104 17105 18803 18805 18816 18822 18832 17073 19321 19323 19349 19352 19356 19360 19361 19363 19364 19365 19854 19859 19861 19865 19866 19874 19918 19964 20038 21134 21635 21650 22691 22798 22799 22802 22807 22812 22813 22815 22942 23014 23039 23054 23056 23577"),
    ("The Burning Crusade", "24044 31134 31331 28524 28572 28573 28767 28768 28770 28771 28773 29924 29993 30082 30090 30902 32332 32348 32374 32471 34176 34214 34247 39769"),
    ("Wrath of the Lich King", "39370 40343 40383 40388 40395 40406 45165 45442 45516 45868 47884 48023 49981 50733 49992 50648 50012 50737 50070 50730 50415 50709 50425 50735 50426 50736 50427 50732 50428 50734 50429 50731 50267 51561 51834 50966 51887 49128 54806"),
]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--items", required=True)
    ap.add_argument("--out", default=os.path.join(base.UPDATES, OUT))
    ap.add_argument("--report", action="store_true", help="also print every item by category")
    a = ap.parse_args()
    items = base.read_items(a.items)
    toys, consumables = base.read_lists()

    rows, seen = [], {}
    for page, groups in (("U", CURIOSITIES), ("F", FISH), ("A", APPEARANCE)):
        for category, ids in groups.items():
            for word in ids.split():
                item = int(word)
                assert item in items, "the core has no item %d" % item
                assert item not in seen, "%d %s is listed twice" % (item, items[item]["name"])
                seen[item] = page
                rows.append((item, page, category))
    lost = [i for i in toys if i in items and items[i]["InventoryType"] != "0" and i not in seen]
    assert not lost, "worn toys without a category: %s" % ", ".join("%d %s" % (i, items[i]["name"]) for i in lost)

    pieces, had = [], set()
    for sort, (tier, ids) in enumerate(SHOWPIECES, 1):
        for word in ids.split():
            item = int(word)
            assert item in items and items[item]["class"] in ("2", "4"), item
            assert item not in had and items[item]["Quality"] not in ("5", "6", "7"), (item, items[item]["name"])
            had.add(item)
            pieces.append((item, tier, sort))

    quote = lambda s: s.replace("'", "''")
    out = ["-- mod-forever-journal, Tofu Worldview: what is on the Collections pages Curiosities and Trophy Fish, and the Armory's Showpiece Weapons (acore_world).",
           "-- Generated by tools/build_curiosities.py; do not edit by hand, correct its lists and rerun it.",
           "-- Check (SQL, acore_world): SELECT Page, COUNT(*) FROM mod_forever_journal_tofu_collections_curiosity GROUP BY Page;  -- %s" % ", ".join("%s %d" % (p, sum(r[1] == p for r in rows)) for p in "AFU"),
           "", "DROP TABLE IF EXISTS `mod_forever_journal_tofu_collections_curiosity`;",
           "CREATE TABLE `mod_forever_journal_tofu_collections_curiosity` (", "  `ItemID` INT UNSIGNED NOT NULL,",
           "  `Page` CHAR(1) NOT NULL COMMENT 'U Curiosities, F Trophy Fish, A Tabards and Shirts; the item is on no other page',",
           "  `Category` VARCHAR(20) NOT NULL COMMENT 'a key of addon/Journal/CollectionTree.lua',", "  `Comment` VARCHAR(100) NOT NULL,", "  PRIMARY KEY (`ItemID`)",
           ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='mod-forever-journal (Tofu): the items of Curiosities and Trophy Fish';", "",
           "INSERT INTO `mod_forever_journal_tofu_collections_curiosity` (`ItemID`, `Page`, `Category`, `Comment`) VALUES",
           ",\n".join("(%d, '%s', '%s', '%s')" % (i, p, c, quote(items[i]["name"])) for i, p, c in rows) + ";", "",
           "DROP TABLE IF EXISTS `mod_forever_journal_tofu_gear_item`;", "CREATE TABLE `mod_forever_journal_tofu_gear_item` (", "  `ItemID` INT UNSIGNED NOT NULL,",
           "  `Tier` VARCHAR(40) NOT NULL,", "  `Sort` SMALLINT UNSIGNED NOT NULL COMMENT 'order of the tier',", "  `Comment` VARCHAR(100) NOT NULL,", "  PRIMARY KEY (`ItemID`)",
           ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='mod-forever-journal (Tofu): the Armory''s Showpiece Weapons';", "",
           "INSERT INTO `mod_forever_journal_tofu_gear_item` (`ItemID`, `Tier`, `Sort`, `Comment`) VALUES",
           ",\n".join("(%d, '%s', %d, '%s')" % (i, t, s, quote(items[i]["name"])) for i, t, s in pieces) + ";", ""]
    with open(a.out, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out))
    if a.report:
        for page, groups in (("U", CURIOSITIES), ("F", FISH), ("A", APPEARANCE)):
            for category, ids in groups.items():
                print("%s %s (%d): %s" % (page, category, len(ids.split()), ", ".join(items[int(i)]["name"] for i in ids.split())))
        for tier, ids in SHOWPIECES:
            print("W %s: %s" % (tier, ", ".join(items[int(i)]["name"] for i in ids.split())))
    moved = [sum(r[0] in t for r in rows) for t in (toys, set(consumables))]
    print("%d rows; %d leave Toys (%d stay), %d leave Consumables (%d stay); %d showpieces" % (len(rows), moved[0], len(toys) - moved[0], moved[1], len(consumables) - moved[1], len(pieces)))


if __name__ == "__main__":
    main()
