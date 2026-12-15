package.path = "./?.lua;./?/init.lua;" .. package.path

local test = require("tests.test_helper")

require("tests.spec.client_profile_spec")
require("tests.spec.bootstrap_spec")

if not test.run() then
    os.exit(1)
end
