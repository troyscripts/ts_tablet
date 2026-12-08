-- TS Tablet: built-in adapter for Apex Scriptz apex_banking and apex_billing.
-- Select it with Config.Banking.Provider = "apex" and/or Config.Billing.Provider = "apex".
--
-- Banking: apex_banking keeps the money on the framework bank account, so the
-- tablet keeps moving money through the framework bridge exactly once. This
-- adapter reads the Apex statement (apex_banking_transactions, by IBAN), shows
-- the job treasury to bosses and writes tablet transfers and tablet invoice
-- payments into the Apex statement. These log rows do not move money.
--
-- Billing: received personal invoices from apex_billing. Paying goes through
-- apex_billing's own PayInvoice export (it charges the bank and credits the
-- issuer); "dispute" maps to Apex's decline.

local BANKING_RESOURCE = "apex_banking"
local BILLING_RESOURCE = "apex_billing"

local function started(resource)
    return GetResourceState(resource) == "started"
end

local function player_name(source)
    local first = Bridge.Framework.GetFirstname(source) or ""
    local last = Bridge.Framework.GetLastname(source) or ""
    local name = (first .. " " .. last):match("^%s*(.-)%s*$")
    return name ~= "" and name or (GetPlayerName(source) or ("Player %s"):format(source))
end

local function clip(text, length)
    text = tostring(text or "")
    return #text > length and text:sub(1, length) or text
end

-- ─── Banking ────────────────────────────────────────────────

local TRANSFER_KINDS = { transfer_in = true, transfer_out = true }

local function apex_iban(source)
    local ok, iban = pcall(function() return exports[BANKING_RESOURCE]:GetIban(source) end)
    return ok and type(iban) == "string" and iban ~= "" and iban or nil
end

local function pretty_kind(kind)
    kind = tostring(kind or ""):gsub("_", " ")
    return (kind:gsub("^%l", string.upper))
end

local function statement(iban)
    if not iban then return {} end
    local limit = math.max(1, math.floor(tonumber(Config.Banking.HistoryLimit) or 50))
    local rows = Bridge.Database.Query([[
        SELECT `id`, `kind`, `from_iban`, `to_iban`, `amount`, `fee`, `label`, `actor`,
            UNIX_TIMESTAMP(`created_at`) AS `ts`
        FROM `apex_banking_transactions`
        WHERE `from_iban` = ? OR `to_iban` = ?
        ORDER BY `id` DESC
        LIMIT ?
    ]], { iban, iban, limit * 2 }) or {}
    local result = {}
    for _, row in ipairs(rows) do
        local kind = row.kind
        local outgoing = row.from_iban == iban
        local incoming = row.to_iban == iban
        -- Apex logs both halves of a transfer with the same IBANs: keep only our half.
        local keep = true
        if kind == "transfer_out" then keep = outgoing end
        if kind == "transfer_in" then keep = incoming end
        if keep and (outgoing or incoming) then
            local tablet_kind
            if TRANSFER_KINDS[kind] then
                tablet_kind = kind
            else
                tablet_kind = outgoing and "withdrawal" or "deposit"
            end
            local label = row.label
            if type(label) ~= "string" or label == "" then label = row.actor or pretty_kind(kind) end
            result[#result + 1] = {
                id = tonumber(row.id),
                kind = tablet_kind,
                amount = tonumber(row.amount) or 0,
                label = tostring(label or ""),
                reference = "apex-" .. tostring(row.id),
                createdAt = (tonumber(row.ts) or 0) * 1000,
            }
            if #result >= limit then break end
        end
    end
    return result
end

local function log_apex_transaction(kind, from_iban, to_iban, amount, label, actor)
    Bridge.Database.Query([[
        INSERT INTO `apex_banking_transactions` (`kind`, `from_iban`, `to_iban`, `amount`, `fee`, `label`, `actor`)
        VALUES (?, ?, ?, ?, 0, ?, ?)
    ]], { kind, from_iban, to_iban, math.floor(amount), clip(label, 80), clip(actor, 80) })
end

local function banking(source, action, data)
    if not started(BANKING_RESOURCE) then
        return { success = false, error = "banking_unavailable" }
    end

    if action == "overview" then
        local data_out = {
            bank = math.max(0, tonumber(Bridge.Framework.GetMoney(source, "bank")) or 0),
            cash = math.max(0, tonumber(Bridge.Framework.GetMoney(source, "cash")) or 0),
            currency = Config.Banking.Currency,
            playerId = source,
            playerName = player_name(source),
            transactions = statement(apex_iban(source)),
            accounts = {},
        }
        -- Job treasury, read-only, for bosses (same rule as the Quasar adapter).
        local job = Bridge.Framework.GetJob(source)
        local enabled_ok, business_enabled = pcall(function() return exports[BANKING_RESOURCE]:IsBusinessEnabled() end)
        if enabled_ok and business_enabled == true and job.isBoss and job.name ~= "" then
            local ok, balance = pcall(function() return exports[BANKING_RESOURCE]:GetBusinessBalance(job.name) end)
            if ok and type(balance) == "number" and balance >= 0 then
                data_out.accounts[1] = { id = job.name, label = job.label ~= "" and job.label or job.name, balance = balance }
            end
        end
        return { success = true, data = data_out }
    end

    if action == "prepareTransfer" then
        local frozen = exports[BANKING_RESOURCE]:IsFrozen(source)
        if frozen then return { success = false, error = "transfer_failed" } end
        local balance = tonumber(Bridge.Framework.GetMoney(source, "bank")) or 0
        if balance < (tonumber(data.amount) or math.huge) then
            return { success = false, error = "insufficient_funds" }
        end
        return { success = true }
    end

    if action == "recordTransfer" then
        local from_iban = apex_iban(source)
        local to_iban = data.target and apex_iban(data.target) or nil
        if not from_iban and not to_iban then return { success = false, error = "request_failed" } end
        local label = "Tablet transfer"
        log_apex_transaction("transfer_out", from_iban, to_iban, data.amount, label, data.senderName)
        log_apex_transaction("transfer_in", from_iban, to_iban, data.amount, label, data.targetName)
        return { success = true }
    end

    if action == "recordPayment" then
        -- apex_billing already logs its own payments through apex_banking.
        if type(data.reference) == "string" and data.reference:sub(1, 5) == "apex:" then
            return { success = true }
        end
        local from_iban = apex_iban(source)
        if not from_iban then return { success = false, error = "request_failed" } end
        log_apex_transaction("withdraw", from_iban, nil, data.amount,
            ("Invoice: %s"):format(tostring(data.label or "")), player_name(source))
        return { success = true }
    end

    return { success = false, error = "invalid_request" }
end

-- ─── Billing ────────────────────────────────────────────────

local function invoice_where(identifier)
    return "`recipient_id` = ? AND `recipient_type` = 'player' AND `status` <> 'draft'", { identifier }
end

local function select_invoices(identifier, extra, parameters, suffix)
    local where, base = invoice_where(identifier)
    local all = {}
    for _, value in ipairs(base) do all[#all + 1] = value end
    for _, value in ipairs(parameters or {}) do all[#all + 1] = value end
    return Bridge.Database.Query(([[
        SELECT `id`, `number`, `issuer_type`, `issuer_name`, `issuer_job`, `title`, `notes`, `items`,
            `total`, `status`, `due_at`, `paid_at`, UNIX_TIMESTAMP(`created_at`) AS `created_unix`
        FROM `apex_billing_invoices`
        WHERE %s %s %s
    ]]):format(where, extra or "", suffix or ""), all) or {}
end

local function describe(row)
    if type(row.notes) == "string" and row.notes ~= "" then return clip(row.notes, 240) end
    local ok, items = pcall(json.decode, row.items or "[]")
    if not ok or type(items) ~= "table" then return "" end
    local parts = {}
    for _, item in ipairs(items) do
        if type(item) == "table" and item.label then
            parts[#parts + 1] = ("%sx %s"):format(tonumber(item.qty) or 1, tostring(item.label))
        end
        if #parts >= 5 then break end
    end
    return table.concat(parts, ", ")
end

local function invoice_dto(row)
    local now = os.time()
    local due = tonumber(row.due_at) or 0
    local paid_at = tonumber(row.paid_at) or 0
    local status_map = { sent = "open", paid = "paid", declined = "disputed", expired = "expired", cancelled = "cancelled" }
    local status = status_map[row.status] or "cancelled"
    if row.status == "sent" and paid_at < 0 then status = "processing" end
    local open = row.status == "sent" and paid_at >= 0
    return {
        amount = tonumber(row.total) or 0,
        amountPaid = row.status == "paid" and (tonumber(row.total) or 0) or 0,
        currency = Config.Billing.Currency,
        description = describe(row),
        direction = "inbox",
        dueAt = due > 0 and due * 1000 or nil,
        id = tostring(row.id),
        isOverdue = open and due > 0 and due < now or false,
        isUnread = false,
        issuedAt = (tonumber(row.created_unix) or now) * 1000,
        issuerLabel = tostring(row.issuer_name or ""),
        issuerAccount = tostring(row.issuer_job or row.issuer_name or ""),
        paymentReference = "#" .. tostring(row.number or row.id),
        status = status,
        title = tostring(row.title or ""),
        canPay = open,
        canDispute = open,
        paidAt = paid_at > 0 and paid_at * 1000 or nil,
    }
end

local function find_owned(identifier, id)
    id = tonumber(id)
    if not id or id % 1 ~= 0 then return nil end
    return select_invoices(identifier, "AND `id` = ?", { id }, "LIMIT 1")[1]
end

local function billing(source, action, data)
    if not started(BILLING_RESOURCE) then
        return { success = false, error = "billing_unavailable" }
    end
    local identifier = Bridge.Framework.GetIdentifier(source)
    if not identifier then return { success = false, error = "billing_unavailable" } end

    if action == "overview" then
        local where, parameters = invoice_where(identifier)
        local summary = Bridge.Database.Query(([[
            SELECT COUNT(CASE WHEN `status` = 'sent' THEN 1 END) AS `open_count`,
                COALESCE(SUM(CASE WHEN `status` = 'sent' THEN `total` ELSE 0 END), 0) AS `open_total`,
                COUNT(CASE WHEN `status` = 'sent' AND `due_at` > 0 AND `due_at` < ? THEN 1 END) AS `overdue_count`
            FROM `apex_billing_invoices` WHERE %s
        ]]):format(where), { os.time(), parameters[1] })[1] or {}
        local urgent = {}
        for _, row in ipairs(select_invoices(identifier, "AND `status` = 'sent'", {},
            "ORDER BY (`due_at` = 0), `due_at`, `id` DESC LIMIT " .. math.floor(tonumber(Config.Billing.UrgentLimit) or 5))) do
            urgent[#urgent + 1] = invoice_dto(row)
        end
        return { success = true, data = {
            currency = Config.Billing.Currency,
            openCount = tonumber(summary.open_count) or 0,
            openTotal = tonumber(summary.open_total) or 0,
            overdueCount = tonumber(summary.overdue_count) or 0,
            supportsDisputes = true,
            supportsSent = false,
            unreadCount = 0,
            urgentInvoices = urgent,
        } }
    end

    if action == "list" then
        if data.direction == "sent" then
            return { success = true, data = { invoices = {}, hasMore = false, nextOffset = 0 } }
        end
        local filter = type(data.filter) == "string" and data.filter or "all"
        local extra, parameters = "", {}
        if filter == "open" then
            extra = "AND `status` = 'sent'"
        elseif filter == "overdue" then
            extra = "AND `status` = 'sent' AND `due_at` > 0 AND `due_at` < ?"
            parameters[#parameters + 1] = os.time()
        elseif filter == "paid" then
            extra = "AND `status` IN ('paid', 'declined', 'cancelled', 'expired')"
        elseif filter ~= "all" then
            return { success = false, error = "invalid_request" }
        end
        local search = type(data.search) == "string" and data.search:sub(1, 80) or ""
        if search ~= "" then
            extra = extra .. " AND (`title` LIKE ? OR `issuer_name` LIKE ? OR `number` LIKE ?)"
            local pattern = "%" .. search .. "%"
            parameters[#parameters + 1] = pattern
            parameters[#parameters + 1] = pattern
            parameters[#parameters + 1] = pattern
        end
        local page = math.max(1, math.floor(tonumber(Config.Billing.PageSize) or 30))
        local offset = math.max(0, math.floor(tonumber(data.offset) or 0))
        parameters[#parameters + 1] = page + 1
        parameters[#parameters + 1] = offset
        local rows = select_invoices(identifier, extra, parameters, "ORDER BY `id` DESC LIMIT ? OFFSET ?")
        local has_more = #rows > page
        if has_more then rows[#rows] = nil end
        local invoices = {}
        for _, row in ipairs(rows) do invoices[#invoices + 1] = invoice_dto(row) end
        return { success = true, data = { invoices = invoices, hasMore = has_more, nextOffset = offset + #invoices } }
    end

    if action == "detail" then
        local row = find_owned(identifier, data.id)
        if not row then return { success = false, error = "invoice_not_found" } end
        return { success = true, data = invoice_dto(row) }
    end

    if action == "markRead" then
        return { success = true, data = { unreadCount = 0 } }
    end

    if action == "dispute" then
        local row = find_owned(identifier, data.id)
        if not row then return { success = false, error = "invoice_not_found" } end
        local ok = exports[BILLING_RESOURCE]:DeclineInvoice(source, tonumber(row.id))
        if not ok then return { success = false, error = "dispute_unavailable" } end
        return { success = true, data = invoice_dto(find_owned(identifier, row.id) or row) }
    end

    if action == "pay" then
        local row = find_owned(identifier, data.id)
        if not row then return { success = false, error = "invoice_not_found" } end
        if row.status == "paid" then return { success = false, error = "invoice_already_paid" } end
        if row.status ~= "sent" then return { success = false, error = "invoice_not_payable" } end
        if (tonumber(row.paid_at) or 0) < 0 then return { success = false, error = "payment_in_progress" } end
        -- The player confirmed this exact amount in the tablet.
        if tonumber(data.amount) ~= (tonumber(row.total) or 0) then
            return { success = false, error = "payment_changed" }
        end
        local ok, why = exports[BILLING_RESOURCE]:PayInvoice(source, tonumber(row.id), "bank")
        if not ok then
            local errors = {
                no_funds = "insufficient_funds", already_paid = "invoice_already_paid",
                busy = "payment_in_progress", expired = "invoice_not_payable", bad_state = "invoice_not_payable",
                not_found = "invoice_not_found", method_disabled = "payment_failed", no_perm = "invoice_not_found",
            }
            return { success = false, error = errors[why] or "payment_failed" }
        end
        return { success = true, data = invoice_dto(find_owned(identifier, row.id) or row) }
    end

    return { success = false, error = "invalid_request" }
end

function Bridge.Finance.Apex(kind, source, action, data)
    data = type(data) == "table" and data or {}
    if kind == "banking" then return banking(source, action, data) end
    if kind == "billing" then return billing(source, action, data) end
    return { success = false, error = "invalid_request" }
end
