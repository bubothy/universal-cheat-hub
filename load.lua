--[[ ==================================================================
     UNIVERSAL CHEAT HUB — loader
     Owner: bubothy   |   Repo: bubothy/universal-cheat-hub

     Paste this one line in Delta (phone or Chromebook):

     loadstring(game:HttpGet("https://raw.githubusercontent.com/bubothy/universal-cheat-hub/main/load.lua"))()

     The loader downloads main.lua from the same repo, one time, and runs it.
     Every failure prints one clear line and stops. It never guesses.
     ================================================================== ]]

local MAIN_URL = "https://raw.githubusercontent.com/bubothy/universal-cheat-hub/main/main.lua"

local function fail(message)
    local text = "[UCH loader] " .. tostring(message)
    if type(warn) == "function" then
        pcall(warn, text)
    end
    pcall(print, text)
end

if type(game) ~= "table" and type(game) ~= "userdata" then
    fail("No game object. Run this inside Roblox with an executor.")
    return
end

if type(game.HttpGet) ~= "function" then
    fail("This executor has no game:HttpGet. The hub cannot download.")
    return
end

local okDownload, body = pcall(function()
    return game:HttpGet(MAIN_URL)
end)

if not okDownload then
    fail("Download failed: " .. tostring(body))
    return
end

if type(body) ~= "string" or #body < 200 then
    fail("Download gave no script text. Check the repo is public and the branch is main.")
    return
end

local head = string.sub(body, 1, 200)
if string.find(head, "<html", 1, true) or string.find(head, "<!DOCTYPE", 1, true) then
    fail("The server sent a web page, not Lua. The repo or file may be missing.")
    return
end
if string.find(body, "404: Not Found", 1, true) then
    fail("main.lua was not found (404). Check the repo name and branch.")
    return
end

if type(loadstring) ~= "function" then
    fail("This executor has no loadstring.")
    return
end

local chunk, loadError = loadstring(body, "UniversalCheatHub")
if type(chunk) ~= "function" then
    fail("main.lua did not compile: " .. tostring(loadError))
    return
end

print("[UCH loader] main.lua downloaded (" .. #body .. " bytes). Starting the hub.")

local okRun, runError = pcall(chunk)
if not okRun then
    fail("main.lua stopped with an error: " .. tostring(runError))
end
