# Graph Report - Summergasm  (2026-12-05)

## Corpus Check
- cluster-only mode — file stats not available

## Summary
- 3302 nodes · 6282 edges · 157 communities (147 shown, 10 thin omitted)
- Extraction: 96% EXTRACTED · 4% INFERRED · 0% AMBIGUOUS · INFERRED: 259 edges (avg confidence: 0.85)
- Token cost: 0 input · 0 output

## Graph Freshness
- Built from commit: `6a11ef6c`
- Run `git rev-parse HEAD` and compare to check if the graph is stale.
- Run `graphify update .` after code changes (no API cost).

## Community Hubs (Navigation)
- Community 0
- Community 1
- Community 2
- Community 3
- Community 4
- Community 5
- Community 6
- Community 7
- Community 8
- Community 9
- Community 10
- Community 11
- Community 12
- Community 13
- Community 14
- Community 15
- Community 16
- Community 17
- Community 18
- Community 19
- Community 20
- Community 21
- Community 22
- Community 23
- Community 24
- Community 25
- Community 26
- Community 27
- Community 28
- Community 29
- Community 30
- Community 31
- Community 32
- Community 33
- Community 34
- Community 35
- Community 36
- Community 37
- Community 38
- Community 39
- Community 40
- Community 41
- Community 42
- Community 43
- Community 44
- Community 45
- Community 46
- Community 47
- Community 48
- Community 49
- Community 50
- Community 51
- Community 52
- Community 53
- Community 54
- Community 55
- Community 56
- Community 57
- Community 58
- Community 59
- Community 60
- Community 61
- Community 62
- Community 63
- Community 64
- Community 65
- Community 66
- Community 67
- Community 68
- Community 69
- Community 70
- Community 71
- Community 72
- Community 73
- Community 74
- Community 75
- Community 76
- Community 77
- Community 78
- Community 79
- Community 80
- Community 81
- Community 82
- Community 83
- Community 84
- Community 85
- Community 86
- Community 87
- Community 88
- Community 89
- Community 90
- Community 91
- Community 92
- Community 93
- Community 94
- Community 95
- Community 96
- Community 97
- Community 98
- Community 99
- Community 100
- Community 101
- Community 102
- Community 103
- Community 104
- Community 105
- Community 106
- Community 107
- Community 108
- Community 109
- Community 110
- Community 111
- Community 112
- Community 113
- Community 114
- Community 115
- Community 116
- Community 117
- Community 118
- Community 119
- Community 120
- Community 121
- Community 122
- Community 123
- Community 124
- Community 125
- Community 126
- Community 127
- Community 128
- Community 129
- Community 130
- Community 131
- Community 132
- Community 133
- Community 134
- Community 135
- Community 136
- Community 137
- Community 138
- Community 139
- Community 140
- Community 141
- Community 142
- Community 143
- Community 144
- Community 145
- Community 146
- Community 148
- Community 149
- Community 150
- Community 151
- Community 152
- Community 153
- Community 154
- Community 155
- Community 156

## God Nodes (most connected - your core abstractions)
1. `SceneRenderer` - 264 edges
2. `EditorImpl` - 123 edges
3. `FoldingMap` - 94 edges
4. `Painter` - 84 edges
5. `Parser` - 74 edges
6. `Compiler` - 67 edges
7. `MaterialTexture` - 63 edges
8. `Layers` - 54 edges
9. `Dialog::Impl` - 52 edges
10. `DialogContext` - 52 edges

## Surprising Connections (you probably didn't know these)
- `setup_lua()` --references--> `Dialog`  [INFERRED]
  src/mylua.cpp → inc/Dialog.hpp
- `pose()` --references--> `FoldingMap`  [INFERRED]
  src/MapOverlay.cpp → inc/FoldingMap.hpp
- `setup_lua()` --references--> `FoldingMap`  [INFERRED]
  src/mylua.cpp → inc/FoldingMap.hpp
- `SceneRenderer::_drawMeshes()` --references--> `FoldingMap`  [INFERRED]
  src/SceneRenderer.cpp → inc/FoldingMap.hpp
- `Layers::update()` --references--> `Data`  [INFERRED]
  src/MapContent.cpp → inc/MapContent.hpp

## Import Cycles
- None detected.

## Communities (157 total, 10 thin omitted)

### Community 0 - "Community 0"
Cohesion: 0.01
Nodes (75): SceneRenderer, ambient, _batches, caustics_speed, depth_of_field, depth_sort, dialog_blur, _dialog_blur_from (+67 more)

### Community 1 - "Community 1"
Cohesion: 0.07
Nodes (50): Value, call_lua_signal_handler(), complete_script_name(), defer_request(), empty_table(), from_lua(), GameVars, get_keys_from_table() (+42 more)

### Community 2 - "Community 2"
Cohesion: 0.03
Nodes (62): EditorImpl, _active, _ask_close, _auto_compile, _auto_spin, _bound, _cam, _card_aspect (+54 more)

### Community 3 - "Community 3"
Cohesion: 0.03
Nodes (38): FoldingMap, _accordion, back, _bend, _bounds_max, _bounds_min, cast_shadow, columns (+30 more)

### Community 4 - "Community 4"
Cohesion: 0.05
Nodes (32): get_ids(), GetLabel(), MapIDCombo(), print_object(), print_objects(), selectVectorElement(), Tooltip(), VectorCombo() (+24 more)

### Community 5 - "Community 5"
Cohesion: 0.08
Nodes (52): find_roll(), get_roll(), plane_rolls(), SceneRenderer::_allocateShadowMaps(), SceneRenderer::clearGradients(), SceneRenderer::clearScrollLayers(), SceneRenderer::_followPlanes(), SceneRenderer::getBlurClamp() (+44 more)

### Community 6 - "Community 6"
Cohesion: 0.05
Nodes (31): DialogBox::applyTextSpeed(), DialogBox::build(), DialogBox::destroy(), DialogBox::finishLine(), DialogBox::present(), DialogBox::_refreshVisibility(), DialogBox::_showLine(), DialogBox::update() (+23 more)

### Community 7 - "Community 7"
Cohesion: 0.04
Nodes (32): Painter, _baked, _baked_fbo, _born, _brush, _color, _compose_fbo, _compose_shader (+24 more)

### Community 8 - "Community 8"
Cohesion: 0.09
Nodes (10): load_character(), main(), MouthAnnotator, normalized_pair(), canonical_id(), load_aliases(), default_expression(), discover_expressions() (+2 more)

### Community 9 - "Community 9"
Cohesion: 0.06
Nodes (26): Layers, _arrive_t, _baked, characters, _height, _hovered, _images, monuments (+18 more)

### Community 10 - "Community 10"
Cohesion: 0.10
Nodes (5): clock_type, EditorImpl::EditorImpl(), lineOffset(), MaterialEditor::findBundleDir(), pingPong()

### Community 11 - "Community 11"
Cohesion: 0.05
Nodes (21): MaterialTexture, auto_reload, _errors, _fbo, _height, _locations, _params, _path (+13 more)

### Community 12 - "Community 12"
Cohesion: 0.10
Nodes (26): compile(), compileFile(), Compiler, _body, _by_path, _ctx, _dyn_helpers, _fn_order (+18 more)

### Community 13 - "Community 13"
Cohesion: 0.06
Nodes (32): ConstInfo, unit, value, Module, ast, chain, consts, dir (+24 more)

### Community 14 - "Community 14"
Cohesion: 0.10
Nodes (19): CharacterData, _aliases, _aliases_loaded, CharacterInfo, color, expressions, _chars, _image_prefixes (+11 more)

### Community 15 - "Community 15"
Cohesion: 0.06
Nodes (28): CompileOptions, fastnoise_path, module_paths, read_file, Result, dependencies, diagnostics, fragment_source (+20 more)

### Community 16 - "Community 16"
Cohesion: 0.10
Nodes (29): allocate(), beginFrame(), captureSnapshot(), clock, compile(), coverage(), define(), draw() (+21 more)

### Community 17 - "Community 17"
Cohesion: 0.11
Nodes (25): Lexer, _col, _line, _pos, describe(), hexComponent(), isDigit(), isHex() (+17 more)

### Community 18 - "Community 18"
Cohesion: 0.11
Nodes (19): MapOverlay, Dialog::anyVisible(), callLocationHook(), Clock, create(), fullyOpen(), hideRenderer(), MapOverlay::close() (+11 more)

### Community 19 - "Community 19"
Cohesion: 0.14
Nodes (15): Vars, colored(), colorJson(), Player::next(), isWordByte(), joinAttrs(), parseHexColor(), Player::Player() (+7 more)

### Community 20 - "Community 20"
Cohesion: 0.06
Nodes (14): SubScene, clear_color, _height, _mask, mask_invert, _out_fbo, _program, _renderers (+6 more)

### Community 21 - "Community 21"
Cohesion: 0.07
Nodes (26): FileAst, header, header_loc, name, stmts, FnParam, def, loc (+18 more)

### Community 22 - "Community 22"
Cohesion: 0.06
Nodes (22): GlobalData, assets_folder, characters_folder, console_display, dialogs_folder, escape_pressed, home_folder, lua_folder (+14 more)

### Community 23 - "Community 23"
Cohesion: 0.20
Nodes (27): characterAtVar(), characterLocation(), characterVar(), clear(), data(), getBool(), getString(), isCharacterShown() (+19 more)

### Community 24 - "Community 24"
Cohesion: 0.12
Nodes (18): color(), hasGlyphs(), mainWindow(), makeAutoIcon(), makeContinueArrow(), makeLogIcon(), makePanel(), makeSolid() (+10 more)

### Community 25 - "Community 25"
Cohesion: 0.07
Nodes (4): Dialog, _impl, Dialog::backgroundColor(), Dialog::setDebugMouths()

### Community 26 - "Community 26"
Cohesion: 0.07
Nodes (24): Button, bubble, icon, max, min, ImagePlane, _applied, foot (+16 more)

### Community 27 - "Community 27"
Cohesion: 0.07
Nodes (19): DialogContext, characters, end_text, L, lines, player, settings, shown_at (+11 more)

### Community 28 - "Community 28"
Cohesion: 0.20
Nodes (16): Ctx, in_body, indent, loc, module, pre, scope, unit (+8 more)

### Community 29 - "Community 29"
Cohesion: 0.12
Nodes (16): DialogChoices::build(), DialogChoices::_center(), DialogChoices::destroy(), DialogChoices::handleInput(), DialogChoices::present(), DialogChoices::_refreshVisibility(), DialogChoices::reveal(), DialogChoices::_show() (+8 more)

### Community 30 - "Community 30"
Cohesion: 0.15
Nodes (13): Box, max, min, Canvas, corner, h, px, w (+5 more)

### Community 31 - "Community 31"
Cohesion: 0.11
Nodes (11): LuaConsoleData, _append_fns, name, recursive, separator, type, f, LuaConsoleData::_appendBaseClass() (+3 more)

### Community 32 - "Community 32"
Cohesion: 0.08
Nodes (19): Dialog::hide(), Dialog::Impl, box, choices, controls, ctx, generation, hidden (+11 more)

### Community 33 - "Community 33"
Cohesion: 0.07
Nodes (25): PointLight, cast_shadows, color, enabled, falloff, follow, follow_offset, halo (+17 more)

### Community 34 - "Community 34"
Cohesion: 0.08
Nodes (22): EmitArgs, gen, in, opt, opt_index, ramp, ramp_type, NodeInput (+14 more)

### Community 35 - "Community 35"
Cohesion: 0.11
Nodes (12): NodeLibrary, _index, _namespaces, _nodes, _self_errors, NodeLibrary::_aliases(), NodeLibrary::_geometry(), NodeLibrary::NodeLibrary() (+4 more)

### Community 36 - "Community 36"
Cohesion: 0.16
Nodes (3): compileCommand(), exeDir(), writeText()

### Community 37 - "Community 37"
Cohesion: 0.10
Nodes (20): Data, characters, locations, roads, style, Road, color, from (+12 more)

### Community 38 - "Community 38"
Cohesion: 0.09
Nodes (19): Clock, Background, color, image, Highlight, color, text, Music (+11 more)

### Community 39 - "Community 39"
Cohesion: 0.10
Nodes (22): Blend, Intersect, Paint, Subtract, ColorCurve, Curve, Fill, angle (+14 more)

### Community 40 - "Community 40"
Cohesion: 0.09
Nodes (20): DialogControls::destroy(), DialogControls::handleInput(), DialogControls::refresh(), DialogControls::_refreshVisibility(), DialogControls, Actions, speed_changed, toggle_log (+12 more)

### Community 41 - "Community 41"
Cohesion: 0.18
Nodes (14): Compiler, _i, _lines, fail(), isPunct(), parseValue(), SrcLine, indent (+6 more)

### Community 42 - "Community 42"
Cohesion: 0.17
Nodes (16): ballistic(), bent(), brokenPath(), circlePath(), Curve, a, b, c (+8 more)

### Community 43 - "Community 43"
Cohesion: 0.09
Nodes (22): Character, color, icon, id, location, unlocked, Pin, character (+14 more)

### Community 44 - "Community 44"
Cohesion: 0.11
Nodes (7): MaterialEditor, on_compiled, on_saved, bundleDir(), instance(), material_editor_setup_lua(), materialPath()

### Community 45 - "Community 45"
Cohesion: 0.25
Nodes (17): StmtPtr, SourceLoc, col, line, offset, Parser::_const(), Parser::_fn(), Parser::_fnParams() (+9 more)

### Community 46 - "Community 46"
Cohesion: 0.11
Nodes (25): name, captures, match, 1, 2, 3, captures, match (+17 more)

### Community 47 - "Community 47"
Cohesion: 0.14
Nodes (16): Dialog::backgroundImage(), Dialog::debugMouths(), Dialog::getEndText(), characters, Dialog::Impl::Impl(), Dialog::isActive(), Dialog::isHidden(), Dialog::isLogOpen() (+8 more)

### Community 48 - "Community 48"
Cohesion: 0.17
Nodes (14): bundleDir(), compileStage(), fromUtf8(), linkProgram(), materialPath(), MaterialTexture::create(), MaterialTexture::getParamNames(), MaterialTexture::hasParam() (+6 more)

### Community 49 - "Community 49"
Cohesion: 0.09
Nodes (16): DialogTails, _debug_logged, _intensity, _order, _rng, _say, _seeds, Shape (+8 more)

### Community 50 - "Community 50"
Cohesion: 0.08
Nodes (23): GPUInstance, blur_clamp, cast_shadow, caustics, caustics_params, caustics_unit, emissive, emissive_unit (+15 more)

### Community 51 - "Community 51"
Cohesion: 0.09
Nodes (15): HotShaders, frag_name, last_check, name, shaders, read_file(), SceneRenderer::dumpShadowMaps(), SceneRenderer::HotShaders::_diagnose() (+7 more)

### Community 52 - "Community 52"
Cohesion: 0.10
Nodes (12): PreviewRenderer, _bg_program, _bg_vao, _h, _msaa_color, _msaa_depth, _msaa_fbo, _resolve_fbo (+4 more)

### Community 53 - "Community 53"
Cohesion: 0.12
Nodes (11): MeshData, has_uv, indices, vertices, computeTangents(), GpuMesh::draw(), loadModel(), makeCard() (+3 more)

### Community 54 - "Community 54"
Cohesion: 0.09
Nodes (15): FoldingMap::_buildIndices(), FoldingMap::_buildRows(), FoldingMap::create(), FoldingMap::draw(), FoldingMap::FoldingMap(), FoldingMap::_rebuild(), FoldingMap::setAccordion(), FoldingMap::setBend() (+7 more)

### Community 55 - "Community 55"
Cohesion: 0.11
Nodes (9): Shaders, SceneRenderer::_drawBatches(), SceneRenderer::_drawHalos(), SceneRenderer::_drawMeshes(), SceneRenderer::_renderHaloOcclusion(), SceneRenderer::_renderLit(), SceneRenderer::_renderShadowMaps(), SceneRenderer::_setTextureUnits() (+1 more)

### Community 56 - "Community 56"
Cohesion: 0.13
Nodes (6): Parser, _errors_at_line, _file, _la, _lex, Parser::_statement()

### Community 57 - "Community 57"
Cohesion: 0.09
Nodes (18): Mouth, dir, foot, info, pos, tag, talking, Pose (+10 more)

### Community 58 - "Community 58"
Cohesion: 0.09
Nodes (16): cursorOnMap(), State, camera, center, closing, closing_t, from_accordion, from_half (+8 more)

### Community 59 - "Community 59"
Cohesion: 0.12
Nodes (15): Character, color, id, name, Script, _audio_dir, _dir, _image_prefixes (+7 more)

### Community 60 - "Community 60"
Cohesion: 0.10
Nodes (18): FnInfo, code, glsl, glsl_name, module, name, pdefs, pnames (+10 more)

### Community 61 - "Community 61"
Cohesion: 0.12
Nodes (22): name, name, name, 1, 2, 3, 4, 4 (+14 more)

### Community 62 - "Community 62"
Cohesion: 0.09
Nodes (21): Frame, chosen, pc, step, vars, Step, choices, Kind (+13 more)

### Community 63 - "Community 63"
Cohesion: 0.09
Nodes (22): Statement, args, attrs, Choice, target, text, choices, color (+14 more)

### Community 64 - "Community 64"
Cohesion: 0.15
Nodes (9): DialogCharacters::build(), DialogCharacters::destroy(), DialogCharacters::mouths(), DialogCharacters::present(), DialogCharacters::_refreshVisibility(), DialogCharacters::update(), DialogCharacters, _slots (+1 more)

### Community 65 - "Community 65"
Cohesion: 0.10
Nodes (10): SceneRenderer::addGradient(), SceneRenderer::addScrollLayer(), SceneRenderer::_buildBatches(), SceneRenderer::_computeShadowReceivers(), SceneRenderer::_cullLights(), SceneRenderer::setGradientStops(), SceneRenderer::_shadowViewProjection(), SceneRenderer::_updateVBOs() (+2 more)

### Community 66 - "Community 66"
Cohesion: 0.30
Nodes (3): qualifiedPath(), sanitize(), parseType()

### Community 67 - "Community 67"
Cohesion: 0.11
Nodes (18): Emitter, NodeDef, doc, emit, equivalent, example, gen_max, gen_min (+10 more)

### Community 68 - "Community 68"
Cohesion: 0.10
Nodes (21): match, name, match, name, patterns, patterns, patterns, patterns (+13 more)

### Community 69 - "Community 69"
Cohesion: 0.17
Nodes (13): Values, dialog_tails, grey_characters, filePath(), find(), get(), load(), lower() (+5 more)

### Community 70 - "Community 70"
Cohesion: 0.16
Nodes (12): reset(), bindTexture(), clearColor(), Painter::_compose(), Painter::create(), Painter::_drawStamps(), Painter::_nextRandom(), Painter::Painter() (+4 more)

### Community 71 - "Community 71"
Cohesion: 0.19
Nodes (13): editDistance(), isIdentifier(), NodeDef::inputIndex(), NodeDef::optionIndex(), NodeLibrary::_add(), NodeLibrary::find(), NodeLibrary::hasNamespace(), NodeLibrary::markdown() (+5 more)

### Community 72 - "Community 72"
Cohesion: 0.11
Nodes (14): GLStateGuard, _blend_enabled, _cull, _depth, _dst_alpha, _dst_rgb, _eq_alpha, _eq_rgb (+6 more)

### Community 73 - "Community 73"
Cohesion: 0.11
Nodes (16): PlaneLighting, blur_clamp, cast_shadow, caustics_color, caustics_fade, caustics_intensity, caustics_map, caustics_tile (+8 more)

### Community 74 - "Community 74"
Cohesion: 0.11
Nodes (14): EditorConfig, asset_paths, bundle_dir, export_path, height, host_window, max_fps, module_paths (+6 more)

### Community 75 - "Community 75"
Cohesion: 0.11
Nodes (18): Hl, Category, Comment, Count, Decl, Function, HexColor, Keyword (+10 more)

### Community 76 - "Community 76"
Cohesion: 0.24
Nodes (5): fromUtf8(), readFile(), settingsFile(), toUtf8(), writeFile()

### Community 77 - "Community 77"
Cohesion: 0.19
Nodes (9): drawHighlightedInput(), highlightSgm(), hlColor(), isDigit(), isHex(), isId(), isIdStart(), oneOf() (+1 more)

### Community 78 - "Community 78"
Cohesion: 0.12
Nodes (14): Def, defaults, duration, kind, label, layers, midpoint, name (+6 more)

### Community 79 - "Community 79"
Cohesion: 0.17
Nodes (9): compileStage(), linkProgram(), MaterialProgram::build(), MaterialProgram::location(), OrbitCamera::orbit(), PreviewRenderer::_end(), PreviewRenderer::PreviewRenderer(), PreviewRenderer::_releaseTargets() (+1 more)

### Community 80 - "Community 80"
Cohesion: 0.13
Nodes (10): OrbitCamera, distance, fov, pitch, target, yaw, OrbitCamera::pan(), OrbitCamera::position() (+2 more)

### Community 81 - "Community 81"
Cohesion: 0.29
Nodes (11): ExprPtr, makeExpr(), Parser::_accept(), Parser::_acceptWord(), Parser::_binary(), Parser::_expr(), Parser::_postfix(), Parser::_primary() (+3 more)

### Community 82 - "Community 82"
Cohesion: 0.12
Nodes (16): Stmt, alias, body, exported, loc, name, params, path (+8 more)

### Community 83 - "Community 83"
Cohesion: 0.18
Nodes (9): Console, buffer, complete, memory, ConsoleAutocomplete, all_keys, cursor, last_key (+1 more)

### Community 84 - "Community 84"
Cohesion: 0.16
Nodes (3): on_finished, Dialog::show(), Dialog::updateAll()

### Community 85 - "Community 85"
Cohesion: 0.33
Nodes (8): cursorOnPlane(), cursorRay(), getLensShift(), lensProjection(), lensVP(), setLensShift(), shifts(), worldToScreen()

### Community 86 - "Community 86"
Cohesion: 0.16
Nodes (7): compileStage(), SubScene::addRenderer(), SubScene::_allocate(), SubScene::create(), SubScene::removeRenderer(), SubScene::resize(), SubScene::SubScene()

### Community 87 - "Community 87"
Cohesion: 0.13
Nodes (12): GridColumn, normal, tangent, u, xz, Vertex, normal, position (+4 more)

### Community 88 - "Community 88"
Cohesion: 0.19
Nodes (11): Handler, Signal, clear(), dispatch(), Entry, handler, id, name (+3 more)

### Community 89 - "Community 89"
Cohesion: 0.13
Nodes (8): DialogInput, back, click, confirm, cursor, cursor_moved, DialogNode, _enabled

### Community 90 - "Community 90"
Cohesion: 0.12
Nodes (15): Layout, box_h, box_left, box_top, box_w, choice_gap, choice_h, choice_w (+7 more)

### Community 91 - "Community 91"
Cohesion: 0.21
Nodes (6): erase(), get(), load(), save(), savePath(), set()

### Community 92 - "Community 92"
Cohesion: 0.13
Nodes (7): Scene, env, filename, path, script, watched_time, Scene::run()

### Community 93 - "Community 93"
Cohesion: 0.13
Nodes (9): Batch, count, first, textures, ScrollLayer, is_setup, planes, width (+1 more)

### Community 94 - "Community 94"
Cohesion: 0.14
Nodes (13): GPULight, color_falloff, position_radius, shadow, shadow_frustum, shadow_params, shadow_vp, terminator_width (+5 more)

### Community 95 - "Community 95"
Cohesion: 0.13
Nodes (14): Script, defaults, duration, kind, label, layers, midpoint, name (+6 more)

### Community 96 - "Community 96"
Cohesion: 0.13
Nodes (14): Background, Checker, Dark, Grey, White, PreviewState, ambient, background (+6 more)

### Community 97 - "Community 97"
Cohesion: 0.13
Nodes (15): Type, Bool, Error, Float, Int, Texture, Vec2, Vec3 (+7 more)

### Community 98 - "Community 98"
Cohesion: 0.15
Nodes (9): Player::back(), MarkupStyle, bold, italic, shake, wave, Player, _history (+1 more)

### Community 99 - "Community 99"
Cohesion: 0.13
Nodes (14): Player::log(), Interpolated, color, text, LogEntry, choice, speaker_color, speaker_markup (+6 more)

### Community 100 - "Community 100"
Cohesion: 0.13
Nodes (15): Kind, Flip, Goto, Hide, Jump, Menu, Play, Return (+7 more)

### Community 101 - "Community 101"
Cohesion: 0.14
Nodes (9): BoundTexture, file_texture, name, uniform, Param, def, name, type (+1 more)

### Community 102 - "Community 102"
Cohesion: 0.15
Nodes (14): name, 0, 0, begin, beginCaptures, end, endCaptures, patterns (+6 more)

### Community 103 - "Community 103"
Cohesion: 0.20
Nodes (8): CmdMemory, color, str, ConsoleMemory, cmds, index, lines, print_console()

### Community 104 - "Community 104"
Cohesion: 0.15
Nodes (13): Style, interchange_ring, pin_icon_size, pin_outline, pin_ring, pin_tip_length, pin_tip_width, road_outline (+5 more)

### Community 105 - "Community 105"
Cohesion: 0.15
Nodes (13): Param, Angle, Height, Offset, Radius, Rotation, Round, Softness (+5 more)

### Community 106 - "Community 106"
Cohesion: 0.15
Nodes (13): Kind, Const, Fn, GlslFn, Import, Let, Output, Param (+5 more)

### Community 107 - "Community 107"
Cohesion: 0.15
Nodes (13): BodyEnv, Arg, loc, used, value, args, decl_scope, depth (+5 more)

### Community 108 - "Community 108"
Cohesion: 0.17
Nodes (6): Signal, state, free_imgui_objects(), exitSummergasm(), material_editor_free(), mylua_free_dialog()

### Community 109 - "Community 109"
Cohesion: 0.18
Nodes (7): GpuMesh, _count, _ibo, _vao, _vbo, GpuMesh::release(), GpuMesh::upload()

### Community 110 - "Community 110"
Cohesion: 0.17
Nodes (12): Kind, Binary, Bool, Call, Color, Ident, Member, Number (+4 more)

### Community 111 - "Community 111"
Cohesion: 0.17
Nodes (11): categories, contributes, grammars, languages, description, displayName, engines, vscode (+3 more)

### Community 112 - "Community 112"
Cohesion: 0.18
Nodes (10): Running, active, def, duration, elapsed, id, last, midpoint_done (+2 more)

### Community 113 - "Community 113"
Cohesion: 0.24
Nodes (8): Layers::_monumentSprite(), Layers::_pinSprite(), Sprite, h, px, texture, w, toSprite()

### Community 114 - "Community 114"
Cohesion: 0.20
Nodes (9): Field, invert, params, shape, texture, param_count, drawLayers(), packField() (+1 more)

### Community 115 - "Community 115"
Cohesion: 0.18
Nodes (9): Options, angle, color, mask, on_done, on_midpoint, palette, softness (+1 more)

### Community 116 - "Community 116"
Cohesion: 0.20
Nodes (4): MaterialProgram, _locations, MaterialProgram::release(), PreviewRenderer::_setupMaterial()

### Community 117 - "Community 117"
Cohesion: 0.18
Nodes (10): Expr, arg_names, components, is_int, kids, loc, num, rgba (+2 more)

### Community 118 - "Community 118"
Cohesion: 0.29
Nodes (6): GlslHelper, code, deps, build(), generic(), glslHelpers()

### Community 119 - "Community 119"
Cohesion: 0.20
Nodes (8): BrushPoint, age, brush_index, color, dir, scale, seed, uv

### Community 120 - "Community 120"
Cohesion: 0.20
Nodes (10): Shape, Box, Circle, Diamond, Full, Heart, Noise, Ramp (+2 more)

### Community 121 - "Community 121"
Cohesion: 0.20
Nodes (9): ParamInfo, def, has_range, is_color, max, min, name, type (+1 more)

### Community 122 - "Community 122"
Cohesion: 0.27
Nodes (5): EmitContext, expandTemplate(), NodeLibrary::_color(), NodeLibrary::_math(), NodeLibrary::_vector()

### Community 123 - "Community 123"
Cohesion: 0.20
Nodes (10): Expect, Decl, FnName, GlslType, Member, Node, None, Option (+2 more)

### Community 124 - "Community 124"
Cohesion: 0.22
Nodes (6): Diagnostic, chain, file, loc, message, warning

### Community 125 - "Community 125"
Cohesion: 0.17
Nodes (5): SceneRenderer::addLight(), SceneRenderer::addMesh(), SceneRenderer::create(), SceneRenderer::removeLight(), SceneRenderer::removeMesh()

### Community 126 - "Community 126"
Cohesion: 0.22
Nodes (7): PlaneRoll, dir, last, offset, plane, speed, sphere

### Community 128 - "Community 128"
Cohesion: 0.29
Nodes (7): Part, Box, Characters, Choices, Controls, Dialog::isPartShown(), Dialog::setPartShown()

### Community 129 - "Community 129"
Cohesion: 0.36
Nodes (5): GLFWwindow, close_callback(), key_callback(), scroll_callback(), set_scroll_callback()

### Community 130 - "Community 130"
Cohesion: 0.25
Nodes (3): Painter::_bakeOldest(), Painter::_stampAll(), Painter::update()

### Community 132 - "Community 132"
Cohesion: 0.25
Nodes (8): PanelState, angle, color, duration, loop, scrub, softness, strips

### Community 133 - "Community 133"
Cohesion: 0.29
Nodes (4): HlSpan, begin, end, kind

### Community 134 - "Community 134"
Cohesion: 0.29
Nodes (3): Painter::_nextFloat(), Painter::pushPoint(), Painter::pushSegment()

### Community 135 - "Community 135"
Cohesion: 0.29
Nodes (7): Kind, Const, Fn, Module, Namespace, Template, Value

### Community 136 - "Community 136"
Cohesion: 0.29
Nodes (7): name, name, 5, 6, captures, match, import

### Community 137 - "Community 137"
Cohesion: 0.33
Nodes (5): fileTypes, name, patterns, $schema, scopeName

### Community 138 - "Community 138"
Cohesion: 0.33
Nodes (5): parsePos(), Pos, Center, Left, Right

### Community 139 - "Community 139"
Cohesion: 0.40
Nodes (3): CursorRay, direction, origin

### Community 141 - "Community 141"
Cohesion: 0.40
Nodes (4): MeshDraw, back_instance, front_instance, mesh

### Community 142 - "Community 142"
Cohesion: 0.40
Nodes (3): SceneRenderer::_setFocus(), SceneRenderer::setFocusFar(), SceneRenderer::setFocusNear()

### Community 143 - "Community 143"
Cohesion: 0.40
Nodes (5): Kind, Gradient, Previous, Solid, Texture

### Community 144 - "Community 144"
Cohesion: 0.40
Nodes (5): Blend, Additive, Alpha, AlphaClip, Opaque

### Community 145 - "Community 145"
Cohesion: 0.40
Nodes (5): strings, begin, end, name, patterns

### Community 148 - "Community 148"
Cohesion: 0.50
Nodes (4): InputKind, Fixed, Gen, Ramp

### Community 149 - "Community 149"
Cohesion: 0.50
Nodes (4): begin, end, patterns, glsl-braces

### Community 150 - "Community 150"
Cohesion: 0.67
Nodes (3): Row, crease, y

### Community 154 - "Community 154"
Cohesion: 0.67
Nodes (3): getLensTargetAspect(), setLensTargetAspect(), SubScene::render()

## Knowledge Gaps
- **1180 isolated node(s):** `Summergasm`, `origin`, `direction`, `Characters`, `Box` (+1175 more)
  These have ≤1 connection - possible missing edges. (Counts symbols only; 1745 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **10 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `SceneRenderer` connect `Community 0` to `Community 65`, `Community 1`, `Community 131`, `Community 4`, `Community 5`, `Community 73`, `Community 141`, `Community 142`, `Community 18`, `Community 50`, `Community 51`, `Community 125`, `Community 55`, `Community 152`, `Community 93`, `Community 94`?**
  _High betweenness centrality (0.137) - this node is a cross-community bridge._
- **Are the 3 inferred relationships involving `FoldingMap` (e.g. with `pose()` and `setup_lua()`) actually correct?**
  _`FoldingMap` has 3 INFERRED edges - model-reasoned connections that need verification._
- **What connects `Summergasm`, `origin`, `direction` to the rest of the system?**
  _1180 weakly-connected nodes found - possible missing edges._
- **Should `Community 0` be split into smaller, more focused modules?**
  _Cohesion score 0.014583957646588753 - nodes in this community are weakly interconnected._
- **Why does `setup_lua()` connect `Community 1` to `Community 0`, `Community 33`, `Community 3`, `Community 70`, `Community 11`, `Community 44`, `Community 47`, `Community 48`, `Community 20`, `Community 85`, `Community 54`, `Community 87`, `Community 86`, `Community 25`, `Community 125`?**
  _High betweenness centrality (0.114) - this node is a cross-community bridge._
- **Are the 3 inferred relationships involving `Parser` (e.g. with `._import()` and `.run()`) actually correct?**
  _`Parser` has 3 INFERRED edges - model-reasoned connections that need verification._
- **Should `Community 1` be split into smaller, more focused modules?**
  _Cohesion score 0.0661189358372457 - nodes in this community are weakly interconnected._