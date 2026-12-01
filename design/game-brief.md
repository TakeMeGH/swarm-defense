# Game Brief: Hold the Wall

## In your words
Before building:
- "i want to make game like great wall film where many swarm enemy and we have castle to defense. it might look like as Sir, We Have an Orc Problem or we march as one. or maybe stick empire vibe for defense the castle but with more variation of turret and variation of troops. so i want a lot of enemy and for now i like to make it the turret and the enemy and the turret just with combination of simple shape like cube ball etc (more like we march as one type of art) for now"

Playing the prototype:
- "okey i play it but the layout kinda boring for me. its just like on straight wall"
- "i like the layout and flow but the tense and the powerfull not yet feel in her"
- "i fell the ammount of turret not many enough. i think better we can scale up the ammount of turret and troops also scale up the ammount of enemy if needed,Swarm not scary"
- "first i feel the fight on the wall is not much like in the great wall film. so maybe more mechanic on that not just all ranged weapon. then i think if an enemy climb a wall this enemy can destroy the turret or we can place troops on the wall so there is fight on the wall"
- "okey its good so i prefer more wide area. no troops that can place on ground but the troops can place on the wall. so i think better to have wide enough area on wall to  allow actions happened there."
- "i think its enough for the prototyping, we can try to impelement it real"

For the brief:
- "castle defense against a huge swarm, fought on the wall with turrets, soldiers and rocks" (picked: Hold the wall)

**Pitch:** Hold a star fort's wide walls against a swarm of thousands: put turrets and soldiers where the climbers land, and drop rocks yourself when the pile reaches the top. *(inferred (strong))*

**Genre:** Castle defense, real-time, 3D

**Controls:** Keyboard and mouse. Number keys pick a turret or wall troop, click to place; click with nothing picked to drop rocks; WASD pan, Q/E rotate, wheel zoom; Space starts the next wave. *(inferred (strong))*

**Question:** Does the real build hold 3,000+ enemies at 60+ FPS and still feel tense, then powerful, over many waves, not just five? *(guessed)*

**Hooks:** *(inferred (strong))*
- A swarm of thousands that piles up at the wall and climbs over it
- The fight is on the wall top: climbers smash turrets, your soldiers meet them
- Rocks you drop yourself

**Intent:**

## Look and references
- Look: simple shapes only (cubes, balls, cylinders), flat colours with roles: red swarm, gold spearmen, blue swordsmen, teal crossbowmen, grey stone fort on sand *(inferred (strong))*
- References: Great Wall (film, the horde on the wall); Sir, We Have an Orc Problem; We March as One (the simple-shape art); "empire vibe for defense the castle"
- View: 3D · Camera: angled orbit camera over the fort, with pan, zoom and rotate *(inferred (strong))*

## First minute
The fort sits on sand with red arrows on the ground at the side(s) the first wave comes from, and 1,200 gold. You put archers on the outer wall spots and a Spearmen squad on the wall at the bastion point, then press Space. 300 swarmers pour in and pile up at the wall foot; the first payoff is a pile collapsing under a cannon shot or an oil pour. *(guessed)*

## Challenge
Real trouble arrives at wave 3 (about 1,300 enemies from two sides, plus the first giant): piles climb the wall, and climbers land on the wall top and smash turrets and soldiers. A loss is the wall HP reaching zero, then a restart. Later waves add sides, brutes and giants, and keep scaling. *(guessed)*

## Core loop
- Build in the pause: spend gold on turrets and wall soldiers on the side(s) shown by the arrows
- Hold the wave: watch the piles, drop rocks, let oil and blades work, send soldiers to the climbers
- Earn gold from kills and a wave-clear bonus, repair and rebuild what was smashed, go again, bigger

## Goal & fail state
- Survive as many waves as you can; there is no last wave
- You lose when the wall HP reaches zero (giants pounding it, or climbers spilling into the fort)
*(inferred (strong))*

## Features
- [ ] Swarm of thousands (swarmers, brutes, giants) that paths to the fort, piles up at the wall and climbs it
- [ ] Star fort with 8 m wall tops and build spots along the outer side
- [ ] Turrets with HP: archer, cannon, ballista
- [ ] Soldiers on the wall: spearmen, swordsmen, crossbowmen, who fight climbers
- [ ] Wall-foot tools: oil cauldron, wall blades, and your own rocks
- [ ] Waves from 1-3 telegraphed sides, a build pause, gold, repair between waves
- [ ] Orbit camera and a HUD (wave, gold, wall HP, enemies)
*(inferred (strong))*

## Keep
-

## Avoid
- No troops placed on the ground; troops only on the wall (your words)
- Not all ranged: the fight on the wall needs melee (your words)
- A single straight wall with identical build spots (you called it boring)

## Out of scope
- Troops on the ground
- Campaign, map selection or more than one fort
- Upgrades, tech tree, save system, multiplayer
- Real art and audio: simple shapes, no music for now
- More turret or troop types than the 5 and 3 above (more variety comes after the first build holds)

## Build order
1. The swarm at scale: spawn, pathing, pile-up at a wall, 3,000+ drawn at 60+ FPS (the riskiest part)
2. The fort, build spots, archers, gold, wall HP: a wave you can win or lose
3. Climbers on the wall and soldiers fighting them
4. Oil, blades, rocks, cannon, ballista, giants
5. Waves from several sides, camera, HUD

---
**Kill condition:** Drop it if the real build cannot hold about 3,000 enemies at 60 FPS after two optimization rounds. *(guessed)*

**Who it's for / what they feel:** Horde-defense fans; tense while the pile climbs, powerful when the wall holds. *(inferred (strong))*

**Games you love / don't:** Love We March as One (the simple-shape art), Sir, We Have an Orc Problem, the Great Wall film (the horde on the wall). Don't love: none named.
