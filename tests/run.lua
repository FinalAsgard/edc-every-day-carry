package.path = "./?.lua;./?/init.lua;" .. package.path

local test = require("tests.test_helper")

require("tests.spec.client_profile_spec")
require("tests.spec.character_key_spec")
require("tests.spec.persistence_spec")
require("tests.spec.lifecycle_spec")
require("tests.spec.libraries_spec")
require("tests.spec.settings_model_spec")
require("tests.spec.requirement_spec")
require("tests.spec.list_editing_spec")
require("tests.spec.carry_summary_spec")
require("tests.spec.library_spec")
require("tests.spec.active_requirements_spec")
require("tests.spec.carry_state_spec")
require("tests.spec.command_router_spec")
require("tests.spec.probe_spec")
require("tests.spec.probes_spec")
require("tests.spec.window_model_spec")
require("tests.spec.bag_scanner_spec")
require("tests.spec.item_info_spec")
require("tests.spec.theme_spec")
require("tests.spec.edc_window_spec")
require("tests.spec.carry_views_spec")
require("tests.spec.lists_views_spec")
require("tests.spec.minimap_button_spec")
require("tests.spec.addon_options_spec")
require("tests.spec.bootstrap_spec")

if not test.run() then
    os.exit(1)
end
