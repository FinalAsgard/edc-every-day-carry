local _, addon = ...

-- Records items in the mail when this character sends a letter that carries
-- what another character asked it for (CarryState:RecordSent), so Supply
-- stops asking for them and the requester's Kit check says "in the mail".
-- EDC never sends: the player clicks Send.
--
-- Best guesses, checked with /edc probe mail:
--   SendMail(recipient, subject, body) is hooked with hooksecurefunc; at that
--   moment the letter's recipient and attachments are snapshotted
--   (the attachments stay in the letter until the send succeeds).
--   MAIL_SEND_SUCCESS records the snapshot; MAIL_FAILED discards it. A
--   SendMail call while a snapshot waits leaves it as it is. Closing
--   the mailbox does not: the send may still succeed after it. A snapshot
--   no event answers is discarded after TIMEOUT_SECONDS (where C_Timer
--   exists). A client missing SendMail, hooksecurefunc or the events simply
--   records nothing.
--
-- The inbox side, for the requester: the first MAIL_INBOX_UPDATE after
-- MAIL_SHOW (the inbox as the server sent it) reads every letter's sender
-- (GetInboxHeaderInfo) and attachments (GetInboxItemLink for the item ID,
-- GetInboxItem for the count), and what is in the mail to this character
-- comes down to what those letters hold (CarryState:ReconcileInbox), so a
-- pickup EDC missed stops reading "in the mail". Anything it can't read
-- for sure (a missing call, a sender not loaded yet, more letters than the
-- inbox shows, an attachment it can't parse) skips it.
local MailWatcher = {
    EVENTS = { "MAIL_SEND_SUCCESS", "MAIL_FAILED", "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED" },
    TIMEOUT_SECONDS = 30,
    -- Attachments a received letter can hold, where the client doesn't say.
    ATTACHMENTS_MAX = 16,
}
addon.MailWatcher = MailWatcher

local Watcher = {}
Watcher.__index = Watcher

-- options: environment, state (CarryState), letterItems (function ->
-- itemID -> count of the letter being written)
function MailWatcher.Create(options)
    return setmetatable({
        environment = options.environment,
        state = options.state,
        letterItems = options.letterItems,
        counts = { snapshots = 0, recorded = 0, discarded = 0, inboxReads = 0, inboxCleared = 0 },
    }, Watcher)
end

-- The character a letter to `name` goes to, or nil: names compared the way
-- the Attach errand does (realm trimmed, case ignored).
function Watcher:Resolve(name)
    local state = self.state
    -- Lowercased before the realm is compared, so "aria-realm" from
    -- "Alfred-Realm" is trimmed like "Aria-Realm".
    local current = string.lower(state.characterName or "")
    local function base(value)
        return type(value) == "string" and string.lower(addon.ErrandPlan.Recipient(string.lower(value), current) or "")
            or ""
    end
    local wanted = base(name)
    if wanted == "" then
        return nil
    end
    local characters = state:Characters()
    local index
    for index = 1, #characters do
        local character = characters[index]
        if not character.current then
            local mailName = state:MailName(character.key) or character.name
            if base(mailName) == wanted then
                return character.key
            end
        end
    end
    return nil
end

-- SendMail was called: remember who it goes to and what it carries. While
-- an earlier letter still waits for its result the call is ignored: the
-- client does not send a second letter then, and the result that comes
-- belongs to the first.
function Watcher:Snapshot(recipient)
    if self.snapshot ~= nil then
        return
    end
    local items = {}
    if type(self.letterItems) == "function" then
        local ok, held = pcall(self.letterItems)
        items = ok and type(held) == "table" and held or {}
    end
    self.counts.snapshots = self.counts.snapshots + 1
    local snapshot = { recipient = recipient, items = items }
    self.snapshot = snapshot
    local timer = self.environment.C_Timer
    if type(timer) == "table" and type(timer.After) == "function" then
        pcall(timer.After, MailWatcher.TIMEOUT_SECONDS, function()
            if self.snapshot == snapshot then
                self.snapshot = nil
                self.counts.discarded = self.counts.discarded + 1
            end
        end)
    end
end

-- One attachment of inbox letter `index`: itemID, count; nil for an empty
-- slot; false when it can't be read for sure.
function Watcher:InboxItem(index, attachment)
    local environment = self.environment
    local ok, name, second, _, fourth = pcall(environment.GetInboxItem, index, attachment)
    if not ok then
        return false
    end
    if name == nil then
        return nil
    end
    local linked
    if type(environment.GetInboxItemLink) == "function" then
        local linkOk, link = pcall(environment.GetInboxItemLink, index, attachment)
        linked = linkOk and type(link) == "string" and tonumber(string.match(link, "item:(%d+)")) or nil
    end
    -- GetInboxItem: name, itemID, texture, count, quality, canUse.
    if type(second) == "number" and type(fourth) == "number" and (linked == nil or linked == second) then
        return second, fourth
    end
    return false
end

-- The open inbox as { [characterKey] = { [itemID] = count } } for each known
-- sender with a letter there, or nil when it can't be read in full.
function Watcher:ReadInbox()
    local environment = self.environment
    if type(environment.GetInboxNumItems) ~= "function" or type(environment.GetInboxHeaderInfo) ~= "function"
        or type(environment.GetInboxItem) ~= "function"
    then
        return nil
    end
    local ok, shown, total = pcall(environment.GetInboxNumItems)
    if not ok or type(shown) ~= "number" or (type(total) == "number" and total > shown) then
        return nil
    end
    local attachments = tonumber(environment.ATTACHMENTS_MAX_RECEIVE) or MailWatcher.ATTACHMENTS_MAX
    local counts = {}
    local index
    for index = 1, shown do
        local headerOk, _, _, sender, _, _, _, _, itemCount = pcall(environment.GetInboxHeaderInfo, index)
        if not headerOk or type(sender) ~= "string" or sender == "" then
            return nil
        end
        local key = self:Resolve(sender)
        if key ~= nil then
            counts[key] = counts[key] or {}
            if type(itemCount) ~= "number" or itemCount > 0 then
                local attachment
                for attachment = 1, attachments do
                    local itemID, count = self:InboxItem(index, attachment)
                    if itemID == false then
                        return nil
                    end
                    if itemID ~= nil then
                        counts[key][itemID] = (counts[key][itemID] or 0) + count
                    end
                end
            end
        end
    end
    return counts
end

-- The inbox arrived after the mailbox opened: once per opening, what is in
-- the mail to this character is matched to it.
function Watcher:OnInbox(event)
    if event == "MAIL_SHOW" then
        self.inboxPending = true
    elseif event == "MAIL_CLOSED" then
        self.inboxPending = nil
    elseif event == "MAIL_INBOX_UPDATE" and self.inboxPending then
        local counts = self:ReadInbox()
        if counts ~= nil then
            self.inboxPending = nil
            self.counts.inboxReads = self.counts.inboxReads + 1
            self.counts.inboxCleared = self.counts.inboxCleared + (self.state:ReconcileInbox(counts) or 0)
        end
    end
end

function Watcher:OnEvent(event)
    if event == "MAIL_SHOW" or event == "MAIL_INBOX_UPDATE" or event == "MAIL_CLOSED" then
        self:OnInbox(event)
        return
    end
    if event ~= "MAIL_SEND_SUCCESS" and event ~= "MAIL_FAILED" then
        return
    end
    local snapshot = self.snapshot
    self.snapshot = nil
    if snapshot == nil then
        return
    end
    if event ~= "MAIL_SEND_SUCCESS" then
        self.counts.discarded = self.counts.discarded + 1
        return
    end
    local key = self:Resolve(snapshot.recipient)
    if key ~= nil and next(snapshot.items) ~= nil then
        local recorded = self.state:RecordSent(key, snapshot.items)
        if recorded ~= nil and next(recorded) ~= nil then
            self.counts.recorded = self.counts.recorded + 1
        end
    end
end

function Watcher:Start()
    local environment = self.environment
    if type(environment.CreateFrame) ~= "function" then
        return false
    end
    local frame = environment.CreateFrame("Frame")
    local index
    for index = 1, #MailWatcher.EVENTS do
        pcall(frame.RegisterEvent, frame, MailWatcher.EVENTS[index])
    end
    frame:SetScript("OnEvent", function(_, event)
        self:OnEvent(event)
    end)
    self.frame = frame
    if type(environment.hooksecurefunc) ~= "function" or type(environment.SendMail) ~= "function" then
        return false
    end
    self.hooked = pcall(environment.hooksecurefunc, "SendMail", function(recipient)
        self:Snapshot(recipient)
    end)
    return self.hooked
end

-- `/edc probe mail`: what EDC saw.
function Watcher:ProbeLines()
    return {
        "EDC mail: send hook " .. (self.hooked and "installed" or "missing (nothing is recorded in transit)")
            .. ", letters seen " .. self.counts.snapshots .. ", recorded " .. self.counts.recorded
            .. ", discarded " .. self.counts.discarded,
        "EDC inbox: read " .. self.counts.inboxReads .. " time(s), items cleared from in the mail "
            .. self.counts.inboxCleared,
    }
end
