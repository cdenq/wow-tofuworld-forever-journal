#!/usr/bin/env python3
"""Tofu Worldview: files every mount, pet, toy, consumable, tabard, and shirt of the Collections pages under one category.

Writes data/sql/db-world/updates/mod_forever_journal_tofu_collections_2026_12_26_00.sql (or --out): the table mod_forever_journal_tofu_collections_category, one row per entry (kind letter, the catalog's id, category key). The names, icons, and order of the categories are in addon/Journal/CollectionTree.lua, and tools/collection_tree_test.lua checks that every key written here is there. An entry with no row shows under Miscellaneous.

Inputs, all read-only:
  --spell-dbc     Data/dbc/Spell.dbc of the server (3.3.5a layout, 234 fields)
  --skill-dbc     Data/dbc/SkillLineAbility.dbc of the server
  --items         item_template.sql of the core's data/sql/base/db_world
  --retail        data/collection.tsv of mod-retail-collection
  --retail-pets   data/pets.tsv of mod-retail-pets
  --report DIR    also writes one text file per kind, category by category, to read through

How an entry is filed: the hand lists (HAND) first, then the first rule that matches. Mounts and pets go by their name, then by their icon's file name, so a few are wrong: add those to HAND and run this again. Toys go by the hand lists, then by whether they are equipment. Consumables go by holiday, item subclass, and what their spell does. Tabards and shirts go by name.
"""

import argparse
import collections
import csv
import os
import re
import struct

HERE = os.path.dirname(os.path.abspath(__file__))
UPDATES = os.path.join(HERE, "..", "data", "sql", "db-world", "updates")
LISTS = "mod_forever_journal_tofu_collections_2026_12_18_00.sql"
SEED = "mod_forever_journal_2026_10_14_00.sql"
OUT = "mod_forever_journal_tofu_collections_2026_12_26_00.sql"
RETAIL_PETS = 410000 # mod-retail-collection: mounts below, companions from here

# ---- mounts and pets: category, then the words that name it, in order of preference. A word matches at a word's start, one with "=" only as a whole word. ----

MOUNT_RULES = [
    ("carpet", "carpet, broom, sweeper, =rug, flying quilt, prismatic disc, flying disc, cloudform, storybook, =kite, witchwick"),
    ("robot", "battlestrider, mechsuit, juggernaut, gearglider, mechano, chopper, mechano-hog, hog's, battle tank, siege tank, war tank, =turbo, turbostrider, motorcycle, deathwheel, treadblade, golem, crawler, shredder, mecha-, mechacycle, mechasuit, =atv, goblin trike, world spinner, meat wagon, crowd pummeler, bunmover, waveshredder, ballistic bronco, trashmaster, deathwalker, annihilator, automa, contraption, mimiron's head, dune buggy, scrapforged"),
    ("flyer", "rocket, flying machine, gyrocopter, copter, skychaser, interceptor, dirigible, zeppelin, airship, jumpjets, warplane, lunar launcher, brewfest bomber, x-53, aerial unit, corsair"),
    ("nether", "netherwing, nether drake, netherdrake, =netherstorm"),
    ("proto", "proto-, proto drake, goredrake"),
    ("dragonhawk", "dragonhawk"),
    ("bat", "dredwing, dreadwing, bloodwing, gravewing, =bat, bloodbat, =fel bat, plaguebat, gloombat, duskflutter, shriekwing"),
    ("undead", "deathcharger, skeletal, undead, bonesteed, gloomcharger, wraithcharger, ghastly, ghoulish, invincible, headless, deathrunner, vilebrood, soul eater, =bone, gargoyle, banshee, =risen, forsaken's, fallen charger, spectral steed, spectral wolf, deathlord, dreadwake, grotesque charger, chilling charger"),
    ("demon", "dreadsteed, felsteed, infernal, felstalker, felhound, ur'zul, wrathsteed, felbroken, =omen, charhound, gloomhound, dreadstalker, blightstalker, felcrusher, felbat, warp stalker, gronnling, felboar"),
    ("void", "void, devourer, gorger, shadowbarb, ny'alotha, mawsworn, mawrat, wastewarped, darkmaul, soulseeker, =maw, shadowguard"),
    ("serpent", "lunarsnake, writhes, serpent, wyrm, worm, wyrmling, =eel, electro eel, slitherer"),
    ("drake", "drake, dragon, vanquisher, vengeance, whelp, timereaver, worldchiller, handmaiden, aspects, twilight harbinger, twilight avenger, chrono corsair, cataclysm, grand wyvern, grand armored wyvern, dragonturtle"),
    ("windrider", "wind rider, windrider, wyvern"),
    ("hippogryph", "hippogryph, hippogriff"),
    ("gryphon", "gryphon, griffin"),
    ("ray", "necroray, stormray, waveray, nether ray, =ray, riding nether, manta, skate"),
    ("turtle", "turtle, tortoise, snail, =slug"),
    ("sea", "hippocampus, seahorse, jellyfish, =jelly, stingray, fathom, shark, crab, marsh hopper, croaker, =frog, toad, wavewhisker, grrloc, crawfish, otter, otto, =seal, dweller, fabious, dolphin, shoreglider, octopus, squid, bottom-feeder, brinedeep, pond nettle, crawdad, lobster, =shrimp, anemone, vashj'ir, crest-horn, waterstrider"),
    ("insect", "=gorm, skyrazor, animite, qiraji, scarab, moth, =bee, honeyback, butterfly, beetle, spider, scorpion, wasp, firefly, =fly, silithid, swarmite, =gnat, cricket, flitter, hornet, mantis, cinderbee, aqir, nerubian, tarantula, crawg, tick, crawler, centipede, krolusk, larva, scorpid, war creeper, skitter"),
    ("talbuk", "talbuk"),
    ("deer", "=deer, =elk, moose, =stag, elderhorn, thorngrazer, runestag, dreamstag, caribou, reindeer, ardenmoth, dreamrunner, breezestrider, lasher's"),
    ("elekk", "elekk"),
    ("mammoth", "mammoth, magmammoth, riverbeast, riverwallow, stegodon, armoredon, chloroceros, rhino, direhorn, triceratops, brutosaur, clefthoof, ruinstrider, mushan, =pango, thunder lizard, trampler, irontusk, rylak"),
    ("strider", "warstrider, hawkstrider, tallstrider, crane, axebeak, ottuk, ostrich, strider, springstrider, lovebird"),
    ("bird", "phoenix, =raven, raven lord, =crow, =owl, hawk, eagle, =roc, feather, parrot, polly, talonguard, al'ar, pterrordax, pterrorwing, direwing, duck, chicken, rooster, turkey, warturkey, gobbler, magpie, peafowl, sharptalon, stormtalon, thunderwing, kaliri, hornbill, albatross, vulture, parakeet, cockatrice, falcon, skyflayer, windcaller, spellwing, pelican, gull, dread raven, corvid, sunfeather, stormcrow, solar spirehawk, chimaera, talon, =wing"),
    ("wolf", "growler, chompactor, bonecrusher, wolf, worg, hound, =dog, =fox, vulpin, packmaster, snarler, wolfhawk, warwolf, hyena, jackal, mastiff, coyote, vulpine, frostwolf, blackpaw, direwolf, bruno, =pup, darkhound, shadehound"),
    ("cat", "furline, grimlynx, prideclaw, dawnsaber, mistsaber, stormsaber, flamesaber, quilen, shredclaw, saber, panther, tiger, lion, leopard, =cat, lynx, nightsaber, manticore, prowler, =stalker, frostsaber, cougar, warstalker, sabertooth, sabercat, shadowblade, larion, kitty, manasaber, panthara, courser of, =cub, moonsaber"),
    ("bear", "bear, owlbear, warbear, yeti, =panda"),
    ("boar", "boar, =pig, =hog, warpig, swine, tusker, =hogrus, warhog, helboar"),
    ("raptor", "raptor, ravasaur, basilisk, crocolisk, lizard, snaplizard, =iguana, salamander, =gecko, scythemaw, falcosaur, skullripper, sauropod, crocodile, bruce, saurolisk, armadillo, tuskscraper, razzashi, snapdragon, swampstalker, sauranok, kommu, dimetrodon, saurid"),
    ("kodo", "kodo, =bull, =yak, =ox, bison, buffalo, tauralus, =cow, bovine, hearthsteed, ram's"),
    ("ram", "=ram, goat, alpaca, sheep, ramolith, llama, bighorn, muskox"),
    ("camel", "camel, dromedary"),
    ("horse", "vorquin, horse, steed, charger, palomino, palamino, pinto, mare, stallion, pony, unicorn, bridle, mustang, donkey, zhevra, zebra, dapple gray, warhorse, =mule, bronco, colt, wilderling, courser, moonbeast, shu-zen, horselord, thoroughbred, =hooves, brown horse, stormhoof"),
    ("elemental", "elemental, =stone, rock, magma, =storm, crystal, cinder, lava, tempest, spirit of, shardhide, geode, living, fathom elemental, primal flame, stonehide"),
    ("plant", "snapvine, lasher, fungal, =spore, mushroom, sporebat, podling, shroom, sporeglider, treant, bloom"),
]

# By the icon's file name, for a name that says nothing.
MOUNT_ICON_RULES = [
    ("carpet", "carpet, broom, book, disc"), ("robot", "mechsuit, mechmount, shreddermech, dwarvenmech, crystalmech, overchargedmech, shreddermount, goblintrike, viciousgoblintrike, hunterkiller, juggernaut, automaton, brokermount, progenitorbot, motorcycle, mechano, mechastrider, mechacycle, siege, golem, vehicle, tank, robot, buggy, wagon"), ("flyer", "rocket, gyrocoptor, copter, airship, zeppelin, jetpack"),
    ("nether", "netherdrake"), ("proto", "protodrake, proto"), ("dragonhawk", "dragonhawk"), ("bat", "vampirebat, kaijubat, batmount, epicbat, felbat, bloodbat"), ("undead", "deathwarg, undead, skeletal, deathcharger, gargoyle, bone"), ("demon", "infernal, felstalker, warlock, dreadsteed, =fel"),
    ("serpent", "sky snake, =writhe, =coiler, coiled horror, writhing brood, serpent, wyrm, worm, eel"), ("drake", "drake, dragon"), ("windrider", "wyvern, windrider"), ("hippogryph", "hippogryph"), ("gryphon", "gryphon"), ("ray", "ray"), ("turtle", "turtle, snail"),
    ("sea", "seahorse, jellyfish, crab, frog, toad, otter, fish, shark, murloc, hopper"), ("insect", "bloodtick, ravager, decomposer, nerubian, moth, bee, beetle, spider, scorpion, silithid, qiraj, mantis, fly, wasp, gnat, crawg"), ("talbuk", "talbuk"), ("deer", "deer, elk, moose, stag"), ("elekk", "elekk"),
    ("mammoth", "hippo, stegodon, kareshroamer, rylak, mammoth, rhino, triceratops, brontosaur, clefthoof, mushan, brutosaur"), ("strider", "hawkstrider, strider, crane"), ("bird", "falcosaur, vulture, 30thbird, phoenix, raven, crow, owl, hawk, eagle, roc, bird, parrot, feather, pterrordax, pterodactyl, chimera"), ("wolf", "hyena, cerberus, wolf, dog, fox, hound, worg"),
    ("cat", "quilen, stalkermount, tiger, panther, lion, saber, =cat, lynx"), ("bear", "redpanda, yeti, wombat, bear"), ("boar", "boar, pig"), ("raptor", "salamander, warpstalker, chameleon, pangolin, raptor, basilisk, crocodile, lizard, crocolisk"), ("kodo", "oxmount, oxhome, kodo, yak, bull"), ("ram", "ram, goat, alpaca"), ("camel", "camel"), ("horse", "kirinmount, horse, charger, steed, pegasus, hose, pinto, mount_ridinghorse"),
    ("void", "void, shadow, maw, devour"), ("elemental", "ragnaros, elemental, stone, fire, storm"), ("carpet", "cloud"), ("plant", "ardenwealdpod, ancientmount, plant, spore, fungal"),
]

PET_RULES = [
    ("holiday", "winter reindeer, father winter, winter's little, tiny snowman, spirit of summer, spring rabbit, plump turkey, peddlefeet, sinister squashling, wolpertinger, pint-sized, =toothy, grumpling, lunar lantern, festival lantern, noblegarden, lovebird, bush chicken, blazing cindercrawler, stout alemental, cursed birman, creepy crate, feline familiar, widget the departed, =lumpy, jingles, naxxy, portentous present, living rose, snow buddy, greench, =argos, =arfus, heartseeker, helpful workshop, igneous flameling, =grunch, =elekk plushie, festive"),
    ("murloc", "murloc, murky, =murki, =terky, =gurky, =lurky, murkimus, murkablo, murkalot, murkidan, grommloc, gillvanas, finduin, murkastrasza, ysergle, brrrgl, thrrrdgl, emerrrgl, murk'atath, grrloc, mrrgl"),
    ("critter", "rabbit, =rat, =hare, squirrel, chipmunk, snowshoe, hedgehog"),
    ("reptile", "=snake, adder, coral snake"),
    ("elemental", "pandaren water, pandaren fire, pandaren air, pandaren earth"),
    ("human", "pandaren monk, oracle hatchling, brawler"),
    ("undead", "crypt fiend"),
    ("spider", "smolderweb, arachnoid"),
    ("object", "pet stone"),
    ("mech", "weather machine, clockbot, lil' xt, mechanical, =robo-chick, robot, -bot, =bot, clockwork, tonk, bombling, lil' smoky, mechanopeep, bot 0d, microbot, warbot, constructor, gyrocopter, alarm-o, blingtron, world destroyer, foe reaper, micro-defender, mini-tank, spider tank, mechantula, xs-001, roboraptor, drone, ultratonk, zeppelin, automaton, personal world, clock'em, fluxfire, rustbolt, iron starlette, =bling, lil' bling, darkmoon tonk, mecha, rocket chicken, turret, coilworm, pocket cannon, automated, overcharged, robo, rebuilt, contraption, wind-up, cog"),
    ("dragon", "whelp, dragon, drake, wyrmling, etherwyrm, netherwhelp, sprite darter, =wyrm, lil' deathwing, spawn of onyxia, nexus, chrominius, infinite, lil' tarecgosa, serpentling, serpent hatchling, thundering, wyrmy, azure windseeker"),
    ("cat", "=cat, =cats, kitten, tabby, siamese, panther, tiger, lion, cub, =saber, lynx, sabertooth, prowler, shadowcat, calico, nightsaber, manx, kitty, mr. bigglesworth, cinder kitten, =ocelot, bobcat"),
    ("dog", "=dog, =pup, pups, puppy, worg, wolf, hound, =fox, corgi, =pug, moon moon, hyena, =tito, jackal, vulpine, husky, ghostpup, coyote, mastiff, =shiba, terrier, =wolvar pup, doggo, foxling"),
    ("bear", "bear, panda, grizzly, koala, =poley"),
    ("frog", "=frog, frog, toad, jubling, mojo, croaker, tadpole, hopper, froglet, =newt, salamander"),
    ("turtle", "turtle, snapjaw, =speedy, tortoise, terrapin"),
    ("snail", "snail, =slug, slug, scooter"),
    ("sea", "=fish, =carp, =crab, strand crawler, =shark, baby shark, crawdad, pinchy, seahorse, sea pony, squid, octopus, otter, =seal, =eel, jelly, =ray, nautilus, lobster, shrimp, whale, clam, starfish, crustacean, tideskipper, leviathan, snips, bucketshell, anemone, manta, coral, dolphin, urchin, hermit, =bass, fry, spineclaw, shore, =gill, tuskarr kite, angler, crabling, =pengu, penguin, mr. chilly, waveling, coralline, mr. crabs, shell, snapper, seagull, =koi, siren"),
    ("reptile", "snake, cobra, serpent, python, viper, crocolisk, lizard, =gecko, iguana, raptor, darting hatchling, deviate hatchling, gundrak hatchling, leaping hatchling, obsidian hatchling, ravasaur, razormaw, razzashi, basilisk, skink, chameleon, muckbreath, snarly, =chuck, moccasin, adder, rattlesnake, kingsnake, racer, crocodile, direhorn, monitor, uromastyx, saurolisk, =asp, =boa, venomfang, croc, alligator, =saur, saurid, tegu, diamondback, sidewinder, ripper, trihorn, dimetrodon, =krolusk"),
    ("bird", "=owl, owl, macaw, cockatiel, cockatoo, parrot, chicken, plymouth, eagle, hawk, senegal, gryphon, hippogryph, dragonhawk, tickbird, strider, =crow, raven, gull, duck, rooster, turkey, goose, swan, robin, kaliri, albatross, crane, phoenix, parakeet, quill, peachick, =chick, peafowl, vulture, flayer, falcon, mulgore hatchling, feather, magpie, miniwing, condor, wind rider, pelican, egret, beak, sparrow, puffin, finch, talon, fledgling, =wren, =jay, cardinal, starling, swallow, polly, tern, heron, windfeather, hatchling"),
    ("spider", "spider, scorpion, scorpid, tarantula, widow, smolderweb, arachnid, skitterling, recluse, weaver, webspinner, =tick, spiderling, scuttler, creepling, arachis"),
    ("insect", "moth, firefly, cockroach, beetle, =bee, butterfly, cricket, =fly, grub, larva, =worm, caterpillar, scarab, silkworm, roach, mantis, dragonfly, wasp, =ant, centipede, silithid, locust, ladybug, =mite, swarm, buzz, hornet, aqir, weevil, flutter, maggot, glow bug, =bug, grasshopper, gnat, leech, crawler, mosquito, wriggler, =bumble, burrower, jumper, cicada, dung"),
    ("demon", "=fel, fel, mini diablo, imp, infernal, demon, succubus, shivarra, ur'zul, =doom, legion, eredar, corgnelius, fiend, observer, sister of temptation, hellhound, terrorguard, sargerite, corrupted nest, wrathling, nibbling, pocket reaver, abyssius"),
    ("void", "void, tentacle, =eye, faceless, n'raqi, abyssal, mindslayer, devourer, aberration, old god, c'thun, yogg, lurker, k'ute, corrupted, shadow, cosmic, dimensional, ethereal, unborn val'kyr, mana wyrmling"),
    ("undead", "ghost, ghoul, skelet, =bone, bone, undead, haunted, skull, banshee, zombie, gargoyle, crypt, spectral, abomination, lil' k.t., mummy, geist, soul, plague, macabre marionette, stitched, =lich, belcher, shade, wraith, scourge, =lost, restless, vengeful, frightened, stinkrot, grotesque, blightbreath, deathwhisper, blood boil, viscidus, boneshard, grave, drudge, blightling, eyeling"),
    ("bat", "=bat, bat, batling"),
    ("plant", "sproutling, lashling, mushroom, sporebat, spore, lasher, =plant, seedling, fungal, sprout, pumpkin, flower, =tree, sapling, ancient sprout, treant, snaplasher, turnip, bloom, thorn, shroom, rooter, sunflower, venus, podling, leaf, petal, =root, blossom, cactus, weed, pinecone, broccoli"),
    ("elemental", "manafiend, elemental, ooze, slime, flame, lava, ember, =wisp, wisp, water, =wave, =ice, snow, frost, rageling, pebble, rock, =stone, geode, crystal, core hound, corefire, =core, cinder, storm, wasteling, spark, blob, =living, cloud, revenant, totem, earthen, globule, essence, magma, fire, toxic, shard, =spirit, fragment of, spirit, =air, breeze, gust, gloop, transmutant, scorchling, =phoenix, ash, sand, mud, sludge, crackling, shale, quartz, harbinger of flame, searing, tempest, =dust"),
    ("human", "argent squire, argent gruntling, pandaren monk, grunty, zergling, tyrael, squire, gruntling, oracle, wolvar, =gnome, goblin, =orc, =peon, enthusiast, fanatic, guardling, naaru, guild page, guild herald, anubisath, gnoll, kobold, =troll, vermling, trader, puppet, knight, faeling, gremlin, guardian, minion, servant, familiar, custodian, brawler, apprentice, champion, tuskarr, =ogre, treasure goblin, yeti, monkey, bananas, snobold, hozen, ettin, gronn, saurok, k'arroc, ape, gorilla, pygmy, brownie, trogg, sasquatch, magnataur, servitor, sentry, sprite, faerie, mantid, broker, steward"),
    ("critter", "bandicoon, raccoon, tanuki, capybara, kapara, rabbit, =rat, squirrel, prairie dog, mouse, sheep, lamb, =pig, piglet, boar, =hare, hare, bunny, ferret, weasel, skunk, raccoon, =mole, marmot, badger, hedgehog, chinchilla, whiskers, fawn, elekk, peanut, willy, =egbert, =lucky, =hamster, beaver, porcupine, armadillo, =goat, calf, horse, pony, =deer, stag, =foal, rodent, gerbil, shrew, =elk, moose, mongoose, opossum, gopher, mr. wiggles, giraffe, =ram, alpaca, =yak, camel, zebra, rhino, mammoth, talbuk, sloth, lemur, critter, meerkat, =vole, chipmunk, =kid, clefthoof, =nuts, stinker, squeaker, brutosaur, bilby, snoot, otter, pachyderm, musk"),
    ("object", "=pet stone, balloon, broom, lantern, =lamp, =tome, libram, grimoire, =torch, =pen, crate, =orb, fetish, tiki, candle, =box, present, kite, =sword, =blade, =book, cauldron, =hearthy, pillow, plush"),
]

PET_ICON_RULES = [
    ("mech", "mechanical, robot, robo, tonk, eng_gizmo, xt002, mechagon, futurebot, cookbot, shreddermount, harvestgolem, progenitorbot, arcanegolem, futurebotpet, sapper"), ("murloc", "murloc"), ("dragon", "whelp, dragon, drake, drakonid, wyrm"), ("cat", "=cat, tiger, panther, lion, lynx, saber, quilen, quilin, manakitty"),
    ("dog", "dog, wolf, fox, hound, worg, corgi, mastiff, hyena, arfus, aussiepup, pixiu"), ("bear", "bear, panda, ursoc, winston"), ("frog", "frog, toad, shaman_hex, axolotl, hornswog, tadpole"), ("turtle", "turtle, speedy, tortollan"), ("snail", "snail, slug"),
    ("sea", "fish, crab, seahorse, squid, octopus, otter, =eel, penguin, shark, jelly, whale, lobster, lobstrok, shrimp, crawdad, sealpet, naga, trilobite, makrura, caveskipper, manaray, diversuit"), ("reptile", "snake, serpent, lizard, raptor, crocodile, crocolisk, basilisk, devilsaur, direhorn, gecko, hydra, chameleon, brontosaur, stegodon, crocsun, compy, viper, warpstalker"),
    ("bird", "=owl, bird, parrot, chicken, crow, raven, hawk, eagle, crane, phoenix, strider, gryphon, feather, vulture, duck, toucan, peacock, woodpecker, kakapo, pterrordax, swallow, windrider, chimera"), ("spider", "spider, scorpion, scorpid, cryptfiend, nerubian, blackstalker"), ("insect", "moth, beetle, butterfly, =bee, =fly, larva, roach, scarab, insect, mantid, wasp, silithid, ladybug, cricket, decomposer, ravager, ahnqiraj, rolypoly"),
    ("demon", "imp, felhunter, demon, infernal, warlock, babyobserver, doomguard, pitlord, monsterhorn"), ("void", "void, tentacle, oldgod, yoggsaron, devourers, tendrils"), ("undead", "ghost, bone, skull, skeleton, undead, ghoul, abomination, necro, mummy, mawhand, mawguard, banshee, kelthuzad"), ("bat", "=bat"),
    ("plant", "plant, mushroom, spore, herb, flower, lasher, seed, treepet, swamppet, ancientprotector, ardenweald_paladin, misc_food_54"), ("elemental", "elemental, =fire, frost, water, stone, slime, ooze, storm, nature, earth, geode, gooil, ragnaros, azerite, bloodboil, jewelcrafting_gem, galewinds, arcane_blast"),
    ("human", "goblin, gnome, =orc, troll, human, pandaren, gnoll, kobold, ogre, naaru, valkier, steward, needledoll, spriggan, berserker, wickerbeast, archon"), ("critter", "rabbit, =rat, squirrel, mouse, sheep, =pig, boar, goat, critter, ferret, deer, elekk, horse, rodent, mole, hedgehog, raccoon, capybara, beaver, skunk, sloth, marmoset, gorilla, babymoose, kirinbaby, dreamfawn, kodo, yakmount, monstertail, marmot"),
]

# ---- hand lists: kind letter -> { catalog id: category } ----

HAND = collections.defaultdict(dict)


def hand(kind, category, ids):
    for word in ids.split():
        assert int(word) not in HAND[kind], (kind, word)
        HAND[kind][int(word)] = category


hand("K", "food", "33924 42433")
hand("K", "holiday", "17402 17403 17404 34411")
hand("K", "alcohol", "4952 23585")
hand("K", "boost", "1322 24520 24522 31451 27553 5421")
hand("K", "potion-other", "24421 38300")
hand("K", "utility", "18297 32971 35946 4598 31535")
hand("K", "fun", "37431 37604 37925 38233 38291 38518 38577 43352 43626 44435 44481 44482 44599 44601 45047 46779 46783 49288 49289 33218 34044 40110 31122 38626 5951")
hand("A", "tabard-event", "43300")
hand("A", "tabard-faction", "23999 32445")
hand("A", "tabard-pvp", "15197 15199 49052 49054")
hand("T", "summon", "1187")
hand("T", "teleport", "6948 24335 18984 18986 30542 30544 40585 40586 44934 44935 45688 45689 45690 45691 48954 48955 48956 48957 51557 51558 51559 51560 48933 28585 54452 37863 52251 50287 43824")
hand("T", "form", "1973 32782 33079 35275 20397 20398 20399 20409 20410 20411 20413 20414 21039 31337 44719 49704 43499 23835 10716 23820 18660 44817 17142 52201 54651 54653")
hand("T", "holiday", "17712 17716 21325 21328 21540 21711 21713 21813 22206 33927 34480 34683 34685 34686 34258 44731 44792 44800 44844 45073 46780 49116 49118 49126 49128 54806 33096 21038 23379 23587 50471 46725 44606 45057")
hand("T", "firework", "5740 9312 9314 9315 9317 9318 19026 41427 23768 23769 23770 23771 25886 21569 24429 18640 18662 33083 38266 45063 32542 49703 34499 54437 54438")
hand("T", "banner", "38578 45011 45013 45014 45015 45016 45017 45018 45019 45020 45021 46843 40601 28788 46874 52252 45037")
hand("T", "food", "32566 42436 42438 42439 43088 44610 44612 44613 44621 44622 44623 44625 44626 44632 44698 744 33219 38301 33223")
hand("T", "gadget", "4945 13509 23767 54343 4388 4397 4403 5507 7506 7734 10577 10587 10645 10719 10720 10727 13382 23831 23832 23836 22728 31666 30847 35227 36862 36863 37254 37460 44820 40768 40895 41121 45631 45984 46029 44430 54212 37198 13171 52253 29532 12650 40354 30690 13379 3456 50259 30841")
hand("T", "summon", "4396 10576 16022 15778 5332 12185 38506 21326 14022 14023 13353 20503 20534 27388 32694 32695 32864 40492 40593 47541 21579 46312 13213 13508")

# ---- reading ----


def dbc(path):
    with open(path, "rb") as f:
        data = f.read()
    _, records, fields, size, _ = struct.unpack("<4s4I", data[:20])
    base = 20 + records * size

    def text(offset):
        start = base + offset
        return data[start:data.index(b"\0", start)].decode("utf-8", "replace")

    return [struct.unpack_from("<%dI" % fields, data, 20 + i * size) for i in range(records)], text


def read_items(path):
    with open(path, encoding="utf-8") as f:
        sql = f.read()
    columns = re.findall(r"^\s+`(\w+)`", sql[:sql.index("INSERT")], re.M)
    items = {}
    for m in re.finditer(r"^\((.*)\)[,;]\s*$", sql, re.M):
        row = next(csv.reader([m[1].replace("\\'", "\x01").replace('\\"', "\x02")], quotechar="'"))
        item = dict(zip(columns, row))
        item["name"] = item["name"].replace("\x01", "'").replace("\x02", '"')
        items[int(item["entry"])] = item
    return items


def read_lists():
    with open(os.path.join(UPDATES, SEED), encoding="utf-8") as f:
        seed = f.read()
    seed = seed[seed.index("INTO `mod_forever_journal_toy`"):]
    seed = seed[:seed.index(";\n")]
    toys = {int(i): "" for i in re.findall(r"^\s*\((\d+),", seed, re.M)}
    with open(os.path.join(UPDATES, LISTS), encoding="utf-8") as f:
        ours = f.read()
    out = re.search(r"DELETE FROM `mod_forever_journal_toy` WHERE `ItemID` IN \(([\d, ]+)\)", ours)
    for i in out[1].split(","):
        toys.pop(int(i), None)
    first, second = ours.split("INSERT INTO `mod_forever_journal_tofu_collections_consumable`")
    toys.update({int(i): text for i, text in re.findall(r"^\((\d+), '(Tofu: .*)'\)", first, re.M)})
    return toys, [int(i) for i in re.findall(r"^\((\d+),", second, re.M)]


# ---- filing ----


def matcher(rules):
    out = []
    for category, words in rules:
        parts = []
        for word in words.split(", "):
            whole = word.startswith("=")
            word = word.lstrip("=")
            parts.append((r"\b" if word[0].isalnum() else "") + re.escape(word) + (r"\b" if whole else ""))
        out.append((category, re.compile("|".join(parts))))
    return out


def first_match(rules, text):
    for category, pattern in rules:
        if pattern.search(text):
            return category
    return None


def file_creature(name, icon, by_name, by_icon):
    # The icon's file name in words: "ability_mount_jungletiger" keeps its parts, and a word may start inside one.
    found = first_match(by_name, name.lower().replace("\u2019", "'"))
    if found:
        return found
    icon = re.sub(r"^(ability_mount_|ability_hunter_pet_|ability_|inv_pet_|inv_misc_|inv_|spell_)", "", icon.lower())
    for category, words in by_icon:
        if any((w[1:] in icon.split("_")) if w.startswith("=") else w in icon for w in words.split(", ")):
            return category
    return "other"


ELIXIR_GUARDIAN = 2
STATS = [("strength", "strength"), ("agility", "agility"), ("stamina", "stamina"), ("intellect", "intellect"), ("spirit", "spirit"), ("armor", "protection"), ("protection", "protection")]
HOLIDAY_NAMES = re.compile(r"brewfest|hallow's end|winter veil|midsummer|noblegarden|lunar festival|pilgrim|dead man|day of the dead|love is in the air|festival dumpling|elder's moonstone|lucky red envelope|rocket recipes|lucky rocket|candy corn|lollipop|candy bar|tricky treat|friendship bracelet|smorc|juggling torch|crudely wrapped|spirit candle|jack-o'-lantern|moonglow|festive|holly|eggnog|gingerbread|egg nog|candy cane|mistletoe|fruitcake|snowball|holiday|cologne|perfume|chocolate|valentine|turkey|pumpkin|pocket full of snow|gently shaken|carefully wrapped|sparkling apple cider|bobbing apple")
PVP_NAMES = re.compile(r"warsong gulch|arathi basin|alterac|defiler's|highlander's|outrider|sentinel .*care|arathor|stormpike|frostwolf|battle standard|seaforium|halaani|venture bay|wintergrasp|star's (tears|lament)|combat (healing|mana)|major combat|crystal (healing|mana) potion|commendation")


def file_consumable(item, spells):
    name = item["name"].lower()
    spell = spells.get(int(item["spellid_1"]), {})
    desc = spell.get("desc", "").lower()
    effects = spell.get("effects", ())
    subclass = int(item["subclass"])
    if int(item["HolidayId"]) or HOLIDAY_NAMES.search(name):
        return "holiday"
    if PVP_NAMES.search(name):
        return "pvp"
    if subclass == 7:
        return "bandage"
    if subclass == 3:
        return "flask"
    if subclass == 4 and name.startswith("scroll"):
        for word, key in STATS:
            if word in name:
                return "scroll-" + key
        return "scroll-other"
    if subclass == 2 and "elixir" in desc:
        if "guardian elixir" in desc:
            return "guardian"
        if "battle elixir" in desc:
            return "battle"
    if subclass == 2:
        return "elixir-other"
    if subclass == 1:
        life, mana = re.search(r"restores? .*(health|life)", desc), re.search(r"restores? .*mana", desc)
        if "absorb" in desc or re.search(r"protection|resistance|invulnerab|stoneshield|ironshield|shielding", name):
            return "protection"
        if life and mana:
            return "rejuvenation"
        if life:
            return "healing"
        if mana:
            return "mana"
        return "potion-other"
    if 100 in effects or re.search(r"alcohol|\bdrunk|inebriat", desc) or re.search(r"\b(ale|wine|rum|grog|mead|lager|stout|brew|whiskey|bourbon|moonshine|port|pilsner|beer|liqueur|liquor|sake|schnapps|brandy|vodka|kvass|merlot|absinthe)\b", name) and not re.search(r"elixir|basted|flask of (fresh|vrykul)", name):
        return "alcohol"
    meal = "while eating" in desc
    drink = "while drinking" in desc
    if meal or drink:
        if "well fed" in desc or re.search(r"spend at least \d+ seconds (eating|drinking)", desc) or "you will" in desc or "also increases" in desc:
            return "bufffood"
        if meal and drink or ("health" in desc and "mana" in desc):
            return "feast"
        return "food" if meal else "drink"
    if subclass == 5:
        if re.search(r"health", desc) and re.search(r"mana", desc):
            return "feast"
        if re.search(r"mana", desc):
            return "drink"
        if "health" in desc:
            return "food"
        return "food"
    if re.search(r"restores? .*(health|life)|heals", desc) and not re.search(r"statue", name):
        return "potion-other"
    if re.search(r"soulstone|mana (gem|jade|citrine|ruby|emerald|agate|sapphire)|stone statue|healthstone", name):
        return "conjured"
    if re.search(r"^increases (your |the player's )?(agility|strength|stamina|intellect|spirit|attack power|spell power|haste|hit|defense|dodge|armor|run speed)|^reduces your fall|increases (stamina|agility|strength|intellect|spirit|spell power|attack power|hit rating|defense rating|haste rating|damage)|movement speed|increases the chance|absorbs|effective stealth|stealth detection|resistances", desc):
        return "boost"
    if re.search(r"grenade|bomb|bundle", name) or re.search(r"decreases? (target|the armor)|puts the enemy|unable to move|reduces an enemy|physical damage caused by the target", desc):
        return "utility"
    if re.search(r"package|supplies|lockbox|scroll case|present|gift|bag of|spice bag|mysterious egg|jar$|spoils", name):
        return "container"
    return "other"


CITIES = r"stormwind|ironforge|darnassus|gnomeregan|exodar|orgrimmar|undercity|thunder bluff|sen'jin|darkspear|silvermoon"
FACTIONS = r"aldor|scryer|argent (crusade|dawn)|cenarion|consortium|ebon blade|frostborn|honor hold|horde expedition|keepers of time|kirin tor|kurenai|lower city|mag'har|ogri'la|sha'tar|sha'tari|shattered sun|sporeggar|thrallmar|valiance|violet eye|warsong offensive|wyrmrest|explorers|taunka|hand of vengeance|silver covenant|sunreaver|timbermaw|netherwing|ashtongue|hydraxian|knights? of|lightbringer|defender|argent"
PVP_TABARDS = r"arathor|defilers|frostwolf|stormpike|silverwing|warsong battle|private|knight's|sergeant|colors|battle tabard|arena|gladiator|contender|competitor|conqueror|merciless|vengeful|wintergrasp|battlemaster|honor|frostwolf"


def file_appearance(item, crafted):
    name = item["name"].lower()
    if int(item["InventoryType"]) == 19:
        if re.search(PVP_TABARDS, name):
            return "tabard-pvp"
        if re.search(CITIES, name):
            return "tabard-city"
        if re.search(FACTIONS, name):
            return "tabard-faction"
        return "tabard-event"
    if int(item["entry"]) in crafted:
        return "shirt-crafted"
    if re.search(r"^(recruit|squire|footpad|neophyte|trapper|apprentice|acolyte|brawler|initiate|rugged trapper|primitive|thug)", name):
        return "shirt-start"
    return "shirt-city" if "doublet" in name and re.search(CITIES, name) else "shirt-other"


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    for name in ("spell-dbc", "skill-dbc", "items", "retail", "retail-pets"):
        parser.add_argument("--" + name, required=True)
    parser.add_argument("--report")
    parser.add_argument("--out", default=os.path.join(UPDATES, OUT))
    args = parser.parse_args()

    records, text = dbc(args.spell_dbc)
    spells = {r[0]: {"name": text(r[136]), "desc": text(r[170]), "effects": r[71:74], "items": r[107:110]} for r in records}
    crafted = {i for s in spells.values() for e, i in zip(s["effects"], s["items"]) if e == 24 and i}
    lines, _ = dbc(args.skill_dbc)
    items = read_items(args.items)
    toys, consumables = read_lists()

    entries = [] # (kind, id, name, category, source)
    by_name, seen = {"M": matcher(MOUNT_RULES), "P": matcher(PET_RULES)}, set()
    by_icon = {"M": MOUNT_ICON_RULES, "P": PET_ICON_RULES}

    def creature(kind, spell, name, icon=""):
        if (kind, spell) in seen:
            return
        seen.add((kind, spell))
        name = re.sub(r"^Summon ", "", name)
        entries.append((kind, spell, name, HAND[kind].get(spell) or file_creature(name, icon, by_name[kind], by_icon[kind]), icon))

    # Every spell an item teaches as a mount or pet, for the ones on no skill line.
    for line in lines:
        if line[1] in (777, 778) and line[2] in spells:
            creature("M" if line[1] == 777 else "P", line[2], spells[line[2]]["name"])
    for item in items.values():
        if item["class"] == "15" and item["subclass"] in ("2", "5"):
            for i in (1, 2):
                spell = int(item["spellid_%d" % i])
                if spell in spells and spell not in (483, 55884):
                    creature("M" if item["subclass"] == "5" else "P", spell, spells[spell]["name"])
    with open(args.retail, encoding="utf-8") as f:
        for row in csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE):
            creature("P" if int(row["id"]) >= RETAIL_PETS else "M", int(row["id"]), row["name"], row["icon"])
    with open(args.retail_pets, encoding="utf-8") as f:
        for row in csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE):
            if row["spell"]:
                creature("P" if row["form"] == "pet" else "M", int(row["spell"]), row["name"], row["icon"])

    for item in sorted(toys):
        it = items.get(item)
        category = HAND["T"].get(item)
        if not category:
            if it and it["name"].startswith("Figurine - "):
                category = "summon"
            elif "equip or proc summon" in toys[item]:
                category = "summon"
            else:
                category = "gear" if it and it["class"] in ("2", "4") else "other"
        entries.append(("T", item, it["name"] if it else "?", category, ""))
    for item in consumables:
        it = items.get(item)
        if it:
            entries.append(("K", item, it["name"], HAND["K"].get(item) or file_consumable(it, spells), spells.get(int(it["spellid_1"]), {}).get("desc", "")[:110]))
    for item, it in items.items():
        if it["InventoryType"] in ("4", "19") and item not in toys and item not in consumables:
            entries.append(("A", item, it["name"], HAND["A"].get(item) or file_appearance(it, crafted), ""))

    known = {(e[0], e[1]) for e in entries}
    for kind in HAND:
        missing = [i for i in HAND[kind] if (kind, i) not in known]
        assert not missing, "hand list %s names ids that are not in the catalog: %s" % (kind, missing)

    counts = collections.Counter((e[0], e[3]) for e in entries)
    for (kind, category), n in sorted(counts.items()):
        print(kind, category, n)
    if args.report:
        os.makedirs(args.report, exist_ok=True)
        for kind in "MPTKA":
            with open(os.path.join(args.report, kind + ".txt"), "w", encoding="utf-8") as f:
                for category in sorted({e[3] for e in entries if e[0] == kind}):
                    f.write("== %s\n" % category)
                    for e in entries:
                        if e[0] == kind and e[3] == category:
                            f.write("%d %s | %s\n" % (e[1], e[2], e[4].replace("\n", " ").replace("\r", " ")))

    filed = sorted({(e[0], e[1], e[3]) for e in entries if e[3] != "other"})
    with open(args.out, "w", encoding="utf-8", newline="\n") as f:
        f.write("-- mod-forever-journal, Tofu Worldview: the category of every entry of the Collections pages (acore_world).\n")
        f.write("-- Generated by tools/build_collection_categories.py; do not edit by hand, correct its rules or hand lists and rerun it. Names and icons of the categories: addon/Journal/CollectionTree.lua. An entry with no row shows under Miscellaneous.\n")
        f.write("-- Check (SQL, acore_world): SELECT COUNT(*) FROM mod_forever_journal_tofu_collections_category;  -- %d\n\n" % len(filed))
        f.write("DROP TABLE IF EXISTS `mod_forever_journal_tofu_collections_category`;\n")
        f.write("CREATE TABLE `mod_forever_journal_tofu_collections_category` (\n  `Kind` CHAR(1) NOT NULL COMMENT 'M mount, P pet, T toy, K consumable, A tabard or shirt',\n  `ID` INT UNSIGNED NOT NULL COMMENT 'the spell of a mount or pet, else the item',\n  `Category` VARCHAR(20) NOT NULL,\n  PRIMARY KEY (`Kind`, `ID`)\n) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='mod-forever-journal (Tofu): categories of the Collections pages';\n\n")
        for start in range(0, len(filed), 1000):
            f.write("INSERT INTO `mod_forever_journal_tofu_collections_category` (`Kind`, `ID`, `Category`) VALUES\n")
            f.write(",\n".join("('%s', %d, '%s')" % row for row in filed[start:start + 1000]) + ";\n")
    print(len(filed), "rows,", len(entries) - len(filed), "unfiled")


if __name__ == "__main__":
    main()
