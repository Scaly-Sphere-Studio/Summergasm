#pragma once

#include "lua_include.hpp"

// Binds TerrainMap & PetanqueSim (see src/Petanque/PetanqueLua.cpp)
void petanque_setup_lua(sol::state& lua);
