# Epic: Hold the Wall

> **Status**: Ready
> **Source**: `design/game-brief.md` (Features and Build order)
> **Engine**: Godot 4.7, GDScript; code root `src/`

## Goal

Hold a star fort's wide walls against a swarm of thousands: put turrets and soldiers where the climbers land, and drop rocks yourself when the pile reaches the top.

## Scope

The brief's Features, one story each:

1. Swarm of thousands (swarmers, brutes, giants) that paths to the fort, piles up at the wall and climbs it
2. Star fort with 8 m wall tops and build spots along the outer side
3. Turrets with HP: archer, cannon, ballista
4. Soldiers on the wall: spearmen, swordsmen, crossbowmen, who fight climbers
5. Wall-foot tools: oil cauldron, wall blades, and your own rocks
6. Waves from 1-3 telegraphed sides, a build pause, gold, repair between waves
7. Orbit camera and a HUD (wave, gold, wall HP, enemies)

## Order

The brief's Build order: the swarm at scale first (the riskiest part), then the fort and a wave you can win or lose, then climbers and soldiers on the wall, then oil, blades and rocks, then waves from several sides, camera and HUD.

## Stories

| # | Story | Type | Status | ADR |
|---|-------|------|--------|-----|
| 001 | Swarm at scale | Logic | Complete | N/A |
| 002 | Star fort and build spots | Integration | Complete | N/A |
| 003 | Turrets with HP | Integration | Complete | N/A |
| 004 | Waves, gold, wall HP and repair | Logic | Complete | N/A |
| 005 | Soldiers on the wall and climbers | Integration | Complete | N/A |
| 006 | Wall-foot tools | Integration | Complete | N/A |
| 007 | Orbit camera and HUD | UI | Complete | N/A |
