-- Pétanque: the court smudged between mènes (config.terrain_rake): the
-- impacts & trails blurred & softened (TerrainMap:rake), the relief
-- untouched. Run in the scene's environment (ptq_require).

local C = petanque_config

-- Smudges the whole court at once (nothing if disabled)
function ptq_rake_smudge ()
    local R = C.terrain_rake
    if (R == nil or not R.enabled or terrain.rake == nil) then return end
    terrain:rake(0, L, R.radius or 0.07, R.keep or 0.65)
end
