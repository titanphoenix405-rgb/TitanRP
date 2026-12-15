#include <a_samp>
#include <https_samp>

// ============================================================
// Titan RolePlay - Account / Username / OTPy Mobile Verification System
// SA-MP 0.3.7 | No database | Single-file gamemode
//
// Create this folder manually before starting the server:
// scriptfiles/Players/
//
// Account files (lowercase filename; original spelling stored inside):
// scriptfiles/Players/canonical_username.txt
// Phone registry: scriptfiles/PhoneNumbers.txt (phone|username, one per line)
//
// Account filenames use lowercase usernames; canonical spelling stays inside each account file.
// ============================================================

#define DIALOG_REGISTER       (1000)
#define DIALOG_LOGIN          (1001)
#define DIALOG_GENDER         (1002)
#define DIALOG_INVALID_USERNAME (1003)
#define DIALOG_TOO_MANY_ATTEMPTS (1004)
#define DIALOG_REGISTER_SUCCESS (1005)
#define DIALOG_LOGIN_SUCCESS    (1006)
#define DIALOG_PHONE            (1007)
#define DIALOG_PHONE_LIMIT      (1008)
#define DIALOG_SMS_CODE         (1009)
#define DIALOG_SMS_WRONG        (1010)
#define DIALOG_SMS_ATTEMPTS     (1011)
#define DIALOG_PHONE_SUCCESS    (1012)
#define DIALOG_SMS_EXPIRED      (1013)
#define DIALOG_REGISTRATION_COOLDOWN (1014)

// Enter the OTPy API key on the server. Never publish it.
#define OTPY_API_KEY "otpy_0O7ExvGZYAzEtTPFzTlRUOMAinnMIKEJ"

// Persistent phone-to-account registry. Create scriptfiles/Players/ manually;
// scriptfiles/PhoneNumbers.txt is created automatically on first registration.


#define MAX_ACCOUNT_NAME      (21)
#define MAX_ACCOUNT_PASSWORD  (129) // 128 input characters + null terminator
#define MAX_ACCOUNT_LINE      (160)


new bool:gPlayerAuthenticated[MAX_PLAYERS];
new bool:gPlayerBusy[MAX_PLAYERS];
new bool:gIsNewRegistration[MAX_PLAYERS];
new gLoginAttempts[MAX_PLAYERS];
new gCanonicalName[MAX_PLAYERS][MAX_ACCOUNT_NAME];
new gPlayerPassword[MAX_PLAYERS][MAX_ACCOUNT_PASSWORD];
new gPlayerGender[MAX_PLAYERS][8];
new gPlayerSkin[MAX_PLAYERS];
new gPendingPassword[MAX_PLAYERS][MAX_ACCOUNT_PASSWORD];
new gPhoneNumber[MAX_PLAYERS][16];
new bool:gPhoneReserved[MAX_PLAYERS];
new gReservedPhone[MAX_PLAYERS][16];
new gAccountRewriteLines[64][MAX_ACCOUNT_LINE];
new gSmsAttempts[MAX_PLAYERS];
new gSmsExpiryTimer[MAX_PLAYERS];
new bool:gPhoneVerified[MAX_PLAYERS];
new bool:gSmsRequestPending[MAX_PLAYERS];
new bool:gSmsVerifyPending[MAX_PLAYERS];
new bool:gSmsExpired[MAX_PLAYERS];
new gOTPySendRequestId[MAX_PLAYERS];
new gOTPyVerifyRequestId[MAX_PLAYERS];
new gOTPyNextRequestId = 4000;

main()
{
}

public OnGameModeInit()
{
DisableInteriorEnterExits();
    SetGameModeText("Android | PC");

    // Temporary test spawn. Final city and coordinates will be designed later.
    AddPlayerClass(0, 1153.9789, -1770.2596, 16.5938, 357.9884, 0, 0, 0, 0, 0, 0);

    // The Players folder must exist. No separate index file is used.
    return 1;
}

public OnGameModeExit()
{
    return 1;
}

// ------------------------------------------------------------
// String helpers
// ------------------------------------------------------------

stock StripLineEnding(string[])
{
    new length = strlen(string);
    while (length > 0 && (string[length - 1] == '\r' || string[length - 1] == '\n'))
    {
        string[length - 1] = '\0';
        length--;
    }
    return 1;
}

stock bool:IsEnglishLetter(character)
{
    if ((character >= 'A' && character <= 'Z') ||
        (character >= 'a' && character <= 'z'))
        return true;

    return false;
}

stock bool:IsValidUsername(const username[])
{
    new nameLength = strlen(username);
    new underscoreCount = 0;
    new leftLetters = 0;
    new rightLetters = 0;

    // 3 letters + "_" + 3 letters = minimum 7 characters.
    if (nameLength < 7 || nameLength > 20)
        return false;

    for (new i = 0; i < nameLength; i++)
    {
        if (username[i] == '_')
        {
            underscoreCount++;
            continue;
        }

        if (!IsEnglishLetter(username[i]))
            return false;

        if (underscoreCount == 0)
            leftLetters++;
        else
            rightLetters++;
    }

    if (underscoreCount != 1)
        return false;

    if (leftLetters < 3 || rightLetters < 3)
        return false;

    return true;
}

stock bool:IsValidPassword(const password[])
{
    new length = strlen(password);

    // SA-MP dialog input is limited; this buffer supports up to 128 characters.
    if (length < 4 || length >= MAX_ACCOUNT_PASSWORD)
        return false;

    for (new i = 0; i < length; i++)
    {
        if (!IsEnglishLetter(password[i]) &&
            !(password[i] >= '0' && password[i] <= '9'))
            return false;
    }

    return true;
}

stock BuildAccountPath(const username[], path[], pathSize)
{
    new normalizedName[MAX_ACCOUNT_NAME];
    new length = strlen(username);

    for (new i = 0; i < length; i++)
    {
        new character = username[i];
        if (character >= 'A' && character <= 'Z')
            character += 32;
        normalizedName[i] = character;
    }
    normalizedName[length] = '\0';

    format(path, pathSize, "Players/%s.txt", normalizedName);
    return 1;
}

stock ShowInvalidUsername(playerid)
{
    ShowPlayerDialog(playerid, DIALOG_INVALID_USERNAME, DIALOG_STYLE_MSGBOX,
        "خطای نام کاربری",
        "نام کاربری انتخاب‌شده قابل تأیید نیست.\n\nلطفاً خارج شوید و یک نام کاربری مناسب برای خود انتخاب کنید.",
        "خروج", "");
    return 1;
}

stock ShowTooManyAttempts(playerid)
{
    ShowPlayerDialog(playerid, DIALOG_TOO_MANY_ATTEMPTS, DIALOG_STYLE_MSGBOX,
        "خطای رمز عبور",
        "شما ۳ بار رمز عبور را اشتباه وارد کرده‌اید، لطفاً بعداً تلاش کنید.",
        "خروج", "");
    return 1;
}

stock ShowRegisterSuccess(playerid)
{
    ShowPlayerDialog(playerid, DIALOG_REGISTER_SUCCESS, DIALOG_STYLE_MSGBOX,
        "ثبت‌نام موفق", "شما با موفقیت حساب کاربری خود را ایجاد کردید.", "ادامه", "");
    return 1;
}

stock ShowLoginSuccess(playerid)
{
    ShowPlayerDialog(playerid, DIALOG_LOGIN_SUCCESS, DIALOG_STYLE_MSGBOX,
        "ورود موفق", "ورود به حساب کاربری با موفقیت انجام شد.", "ادامه", "");
    return 1;
}

// ------------------------------------------------------------
// Registration and login dialogs
// ------------------------------------------------------------

stock ShowRegisterDialog(playerid, const errorText[] = "")
{
    new message[512];

    if (errorText[0] != '\0')
        format(message, sizeof(message), "برای ایجاد حساب کاربری، لطفاً یک رمز عبور برای خود انتخاب کنید.\n\n• حداقل ۴ کاراکتر داشته باشد.\n• فقط شامل حروف انگلیسی و اعداد باشد.\n• استفاده از نمادها و فاصله مجاز نیست.\n\n%s", errorText);
    else
        format(message, sizeof(message), "برای ایجاد حساب کاربری، لطفاً یک رمز عبور برای خود انتخاب کنید.\n\n• حداقل ۴ کاراکتر داشته باشد.\n• فقط شامل حروف انگلیسی و اعداد باشد.\n• استفاده از نمادها و فاصله مجاز نیست.");

    ShowPlayerDialog(playerid, DIALOG_REGISTER, DIALOG_STYLE_PASSWORD,
        "ایجاد حساب کاربری", message, "ایجاد حساب", "انصراف");
    return 1;
}

stock ShowLoginDialog(playerid, const errorText[] = "")
{
    new message[256];

    if (errorText[0] != '\0')
        format(message, sizeof(message), "برای ورود به حساب کاربری، لطفاً رمز عبور خود را وارد کنید.\n\n%s", errorText);
    else
        format(message, sizeof(message), "برای ورود به حساب کاربری، لطفاً رمز عبور خود را وارد کنید.");

    ShowPlayerDialog(playerid, DIALOG_LOGIN, DIALOG_STYLE_PASSWORD,
        "ورود به حساب کاربری", message, "ورود", "انصراف");
    return 1;
}

stock ShowGenderDialog(playerid)
{
    ShowPlayerDialog(playerid, DIALOG_GENDER, DIALOG_STYLE_MSGBOX,
        "انتخاب جنسیت", "لطفاً جنسیت شخصیت خود را انتخاب کنید.", "مرد", "زن");
    return 1;
}

// ------------------------------------------------------------
// OTPy mobile verification dialogs and helpers
// ------------------------------------------------------------

stock ShowPhoneDialog(playerid, const errorText[] = "")
{
    new message[384];
    format(message, sizeof(message),
        "لطفاً شماره موبایل خود را وارد کنید تا کد تأیید برای شما ارسال شود.\n\n• هر شماره موبایل فقط برای ایجاد حداکثر ۳ حساب کاربری قابل استفاده است.%s%s",
        errorText[0] ? "\n\n" : "", errorText);
    ShowPlayerDialog(playerid, DIALOG_PHONE, DIALOG_STYLE_INPUT,
        "تأیید شماره موبایل", message, "ادامه", "انصراف");
    return 1;
}
stock ShowPhoneLimitDialog(playerid)
{
    ShowPlayerDialog(playerid, DIALOG_PHONE_LIMIT, DIALOG_STYLE_MSGBOX,
        "محدودیت شماره موبایل",
        "این شماره موبایل قبلاً برای حداکثر تعداد حساب‌های مجاز استفاده شده است.",
        "برگشت", "");
    return 1;
}
stock ShowSmsCodeDialog(playerid, const errorText[] = "")
{
    new message[320];
    format(message, sizeof(message),
        "کد تأیید ۶ رقمی به شماره موبایل شما ارسال شد.\n\nلطفاً کد دریافتی را وارد کنید.\n\n• کد تأیید تا ۵ دقیقه اعتبار دارد.%s%s",
        errorText[0] ? "\n\n" : "", errorText);
    ShowPlayerDialog(playerid, DIALOG_SMS_CODE, DIALOG_STYLE_INPUT,
        "تأیید شماره موبایل", message, "تأیید", "برگشت");
    return 1;
}
stock ShowSmsWrongDialog(playerid)
{
    ShowPlayerDialog(playerid, DIALOG_SMS_WRONG, DIALOG_STYLE_MSGBOX,
        "کد تأیید اشتباه",
        "کد تأیید واردشده اشتباه است، لطفاً دوباره تلاش کنید.", "بازگشت", "");
    return 1;
}
stock ShowSmsAttemptsDialog(playerid)
{
    ShowPlayerDialog(playerid, DIALOG_SMS_ATTEMPTS, DIALOG_STYLE_MSGBOX,
        "خطای کد تأیید",
        "شما ۳ بار کد تأیید را اشتباه وارد کرده‌اید.\n\nثبت‌نام شما انجام نشد. لطفاً بعداً دوباره تلاش کنید.",
        "خروج", "");
    return 1;
}
stock ShowPhoneSuccessDialog(playerid)
{
    ShowPlayerDialog(playerid, DIALOG_PHONE_SUCCESS, DIALOG_STYLE_MSGBOX,
        "تأیید موفق", "شماره موبایل شما با موفقیت تأیید شد.", "ادامه", "");
    return 1;
}
stock ShowSmsExpiredDialog(playerid)
{
    ShowPlayerDialog(playerid, DIALOG_SMS_EXPIRED, DIALOG_STYLE_MSGBOX,
        "انقضای کد تأیید",
        "مهلت وارد کردن کد تأیید به پایان رسیده است.\n\nلطفاً دوباره تلاش کنید.",
        "بازگشت", "");
    return 1;
}
stock ShowRegistrationCooldownDialog(playerid)
{
    ShowPlayerDialog(playerid, DIALOG_REGISTRATION_COOLDOWN, DIALOG_STYLE_MSGBOX,
        "محدودیت ثبت‌نام",
        "به دلیل وارد کردن کد تأیید اشتباه بیش از حد مجاز، امکان ثبت‌نام شما در حال حاضر وجود ندارد.\n\nلطفاً دقایقی دیگر دوباره تلاش کنید.",
        "خروج", "");
    return 1;
}
stock bool:IsValidIranPhone(const phone[])
{
    if (strlen(phone) != 11 || phone[0] != '0' || phone[1] != '9') return false;
    for (new i = 0; i < 11; i++)
        if (phone[i] < '0' || phone[i] > '9') return false;
    return true;
}
stock bool:IsSixDigitCode(const code[])
{
    if (strlen(code) != 6) return false;
    for (new i = 0; i < 6; i++)
        if (code[i] < '0' || code[i] > '9') return false;
    return true;
}
stock SendOTPyCode(playerid)
{
    new json[64];
    format(json, sizeof(json), "{\"phone\":\"%s\"}", gPhoneNumber[playerid]);
    https_set_bearer_once(OTPY_API_KEY);
    https_jsonf(json);
    https_set_timeout_once(15000);
    gSmsRequestPending[playerid] = true;
    gOTPyNextRequestId++;
    if (gOTPyNextRequestId < 4001) gOTPyNextRequestId = 4001;
    gOTPySendRequestId[playerid] = gOTPyNextRequestId;
    https(gOTPySendRequestId[playerid], HTTPS_POST, "https://api.otpy.ir/v1/otp/send", "", "OnOTPySendResponse");
    return 1;
}
stock VerifyOTPyCode(playerid, const code[])
{
    new json[96];
    format(json, sizeof(json), "{\"phone\":\"%s\",\"code\":\"%s\"}", gPhoneNumber[playerid], code);
    https_set_bearer_once(OTPY_API_KEY);
    https_jsonf(json);
    https_set_timeout_once(15000);
    gSmsVerifyPending[playerid] = true;
    gOTPyNextRequestId++;
    if (gOTPyNextRequestId < 4001) gOTPyNextRequestId = 4001;
    gOTPyVerifyRequestId[playerid] = gOTPyNextRequestId;
    https(gOTPyVerifyRequestId[playerid], HTTPS_POST, "https://api.otpy.ir/v1/otp/verify", "", "OnOTPyVerifyResponse");
    return 1;
}
forward ExpireMobileCode(playerid);
public ExpireMobileCode(playerid)
{
    gSmsExpiryTimer[playerid] = 0;
    if (!IsPlayerConnected(playerid) || gPhoneVerified[playerid]) return 1;
    gSmsExpired[playerid] = true;
    ReleasePhoneReservation(playerid);
    if (!gSmsVerifyPending[playerid]) ShowSmsExpiredDialog(playerid);
    return 1;
}

// ------------------------------------------------------------
// Persistent 5-minute registration cooldown
// Stored in Players/ beside account files; survives reconnects/restarts.
// ------------------------------------------------------------

stock bool:IsLeapYear(year)
{
    return ((year % 4 == 0 && year % 100 != 0) || (year % 400 == 0));
}

stock GetDaysInMonth(month, year)
{
    switch (month)
    {
        case 1, 3, 5, 7, 8, 10, 12: return 31;
        case 4, 6, 9, 11: return 30;
        case 2: return IsLeapYear(year) ? 29 : 28;
    }
    return 30;
}

stock GetCurrentTimestamp()
{
    new year, month, day, hour, minute, second;
    new days = 0;
    getdate(year, month, day);
    gettime(hour, minute, second);
    for (new y = 1970; y < year; y++)
        days += IsLeapYear(y) ? 366 : 365;
    for (new m = 1; m < month; m++)
        days += GetDaysInMonth(m, year);
    days += day - 1;
    return (days * 86400) + (hour * 3600) + (minute * 60) + second;
}

stock BuildCooldownPath(const username[], path[], pathSize)
{
    new normalizedName[MAX_ACCOUNT_NAME];
    new length = strlen(username);
    for (new i = 0; i < length; i++)
    {
        new character = username[i];
        if (character >= 'A' && character <= 'Z') character += 32;
        normalizedName[i] = character;
    }
    normalizedName[length] = '\0';
    format(path, pathSize, "Players/%s.cooldown", normalizedName);
    return 1;
}

stock SaveRegistrationCooldown(const username[])
{
    new path[64], line[32];
    new File:handle;
    BuildCooldownPath(username, path, sizeof(path));
    handle = fopen(path, io_write);
    if (!handle) return 0;
    format(line, sizeof(line), "Until=%d", GetCurrentTimestamp() + 300);
    fwrite(handle, line);
    fputchar(handle, '\r', false);
    fputchar(handle, '\n', false);
    fclose(handle);
    return 1;
}

stock GetRegCooldownRemain(const username[])
{
    new path[64], line[64], timestampText[24];
    new File:handle;
    new untilTimestamp = 0;
    BuildCooldownPath(username, path, sizeof(path));
    if (!fexist(path)) return 0;
    handle = fopen(path, io_read);
    if (!handle) return 0;
    while (fread(handle, line, sizeof(line)))
    {
        StripLineEnding(line);
        if (!strcmp(line, "Until=", false, 6))
        {
            strmid(timestampText, line, 6, strlen(line), sizeof(timestampText));
            untilTimestamp = strval(timestampText);
            break;
        }
    }
    fclose(handle);
    if (untilTimestamp <= GetCurrentTimestamp())
    {
        fremove(path);
        return 0;
    }
    return untilTimestamp - GetCurrentTimestamp();
}

// ------------------------------------------------------------
// Account file read / write
// Format:
// Username=Canonical_Name
// Password=plain-text-password
// RegisterDate=YYYY/MM/DD
// RegisterTime=HH:MM
// Phone=09123456789
// Gender=Male|Female
// Skin=0|59|193
// ------------------------------------------------------------

stock bool:LoadAccountPassword(const requestedName[], canonicalName[], canonicalSize, password[], passwordSize, gender[], genderSize, &skin)
{
    new path[64];
    new File:handle;
    new line[MAX_ACCOUNT_LINE];
    new fileUsername[MAX_ACCOUNT_NAME];
    new filePassword[MAX_ACCOUNT_PASSWORD];
    new skinText[8];
    new bool:hasUsername = false;
    new bool:hasPassword = false;
    new bool:hasDate = false;
    new bool:hasTime = false;

    fileUsername[0] = '\0';
    filePassword[0] = '\0';
    canonicalName[0] = '\0';
    format(gender, genderSize, "Pending");
    skin = 0;

    BuildAccountPath(requestedName, path, sizeof(path));

    if (!fexist(path))
        return false;

    handle = fopen(path, io_read);
    if (!handle)
        return false;

    while (fread(handle, line, sizeof(line)))
    {
        StripLineEnding(line);

        if (!strcmp(line, "Username=", false, 9))
        {
            strmid(fileUsername, line, 9, strlen(line), sizeof(fileUsername));
            hasUsername = true;
        }
        else if (!strcmp(line, "Password=", false, 9))
        {
            strmid(filePassword, line, 9, strlen(line), sizeof(filePassword));
            hasPassword = true;
        }
        else if (!strcmp(line, "RegisterDate=", false, 13))
        {
            hasDate = (strlen(line) == 23);
        }
        else if (!strcmp(line, "RegisterTime=", false, 13))
        {
            hasTime = (strlen(line) == 18);
        }
        else if (!strcmp(line, "Gender=", false, 7))
        {
            strmid(gender, line, 7, strlen(line), genderSize);
        }
        else if (!strcmp(line, "Skin=", false, 5))
        {
            strmid(skinText, line, 5, strlen(line), sizeof(skinText));
            skin = strval(skinText);
        }
    }

    fclose(handle);

    if (!hasUsername || !hasPassword || !hasDate || !hasTime)
        return false;

    if (!IsValidUsername(fileUsername) || strcmp(fileUsername, requestedName, true))
        return false;

    if (!IsValidPassword(filePassword))
        return false;

    if (strcmp(gender, "Pending", true) &&
        strcmp(gender, "Male", true) &&
        strcmp(gender, "Female", true))
        return false;

    if ((strcmp(gender, "Pending", true) == 0 && skin != 0) ||
        (strcmp(gender, "Male", true) == 0 && skin != 59) ||
        (strcmp(gender, "Female", true) == 0 && skin != 193))
        return false;

    format(canonicalName, canonicalSize, "%s", fileUsername);
    format(password, passwordSize, "%s", filePassword);
    return true;
}

stock bool:AccountHasPhone(const username[], const phone[])
{
    new path[64], line[MAX_ACCOUNT_LINE], storedPhone[16];
    new File:handle;
    BuildAccountPath(username, path, sizeof(path));
    if (!fexist(path)) return false;
    handle = fopen(path, io_read);
    if (!handle) return false;
    while (fread(handle, line, sizeof(line)))
    {
        StripLineEnding(line);
        if (!strcmp(line, "Phone=", false, 6))
        {
            strmid(storedPhone, line, 6, strlen(line), sizeof(storedPhone));
            fclose(handle);
            return !strcmp(storedPhone, phone, false);
        }
    }
    fclose(handle);
    return false;
}

stock GetPhoneReservationCount(const phone[], playerid = -1)
{
    new count = 0;
    for (new i = 0; i < MAX_PLAYERS; i++)
    {
        if (i == playerid || !gPhoneReserved[i])
            continue;
        if (!strcmp(gReservedPhone[i], phone, false))
            count++;
    }
    return count;
}

stock ReleasePhoneReservation(playerid)
{
    gPhoneReserved[playerid] = false;
    gReservedPhone[playerid][0] = '\0';
    return 1;
}

stock ReservePhoneNumber(playerid, const phone[])
{
    ReleasePhoneReservation(playerid);
    gPhoneReserved[playerid] = true;
    format(gReservedPhone[playerid], sizeof(gReservedPhone[]), "%s", phone);
    return 1;
}

stock bool:PhoneRegistryHasEntry(const phone[], const username[])
{
    new line[96], storedPhone[16], storedUsername[MAX_ACCOUNT_NAME];
    new separator;
    new File:handle;
    if (!fexist("PhoneNumbers.txt")) return false;
    handle = fopen("PhoneNumbers.txt", io_read);
    if (!handle) return false;
    while (fread(handle, line, sizeof(line)))
    {
        StripLineEnding(line);
        separator = strfind(line, "|", true);
        if (separator == 11)
        {
            strmid(storedPhone, line, 0, separator, sizeof(storedPhone));
            strmid(storedUsername, line, separator + 1, strlen(line), sizeof(storedUsername));
            if (!strcmp(storedPhone, phone, false) &&
                !strcmp(storedUsername, username, true) && AccountHasPhone(storedUsername, phone))
            {
                fclose(handle);
                return true;
            }
        }
    }
    fclose(handle);
    return false;
}

stock bool:AppendPhoneRegistry(const phone[], const username[])
{
    new File:handle;
    new line[64];
    if (PhoneRegistryHasEntry(phone, username)) return true;
    handle = fopen("PhoneNumbers.txt", io_append);
    if (!handle) return false;
    format(line, sizeof(line), "%s|%s", phone, username);
    fwrite(handle, line);
    fputchar(handle, '\r', false);
    fputchar(handle, '\n', false);
    fclose(handle);
    return true;
}

stock GetPhoneAccountCount(const phone[])
{
    new File:handle;
    new line[96], storedPhone[16], storedUsername[MAX_ACCOUNT_NAME];
    new separator, count = 0;
    if (!fexist("PhoneNumbers.txt")) return 0;
    handle = fopen("PhoneNumbers.txt", io_read);
    if (!handle) return -1;
    while (fread(handle, line, sizeof(line)))
    {
        StripLineEnding(line);
        separator = strfind(line, "|", true);
        if (separator == 11)
        {
            strmid(storedPhone, line, 0, separator, sizeof(storedPhone));
            strmid(storedUsername, line, separator + 1, strlen(line), sizeof(storedUsername));
            // Ignore stale registry entries if an account was deleted or its phone changed.
            if (!strcmp(storedPhone, phone, false) && AccountHasPhone(storedUsername, phone))
                count++;
        }
    }
    fclose(handle);
    return count;
}

stock bool:SaveNewAccount(const username[], const password[], const phone[], const gender[], skinid)
{
    new path[64], dateString[16], timeString[16];
    new year, month, day, hour, minute, second;
    new File:handle;
    new line[MAX_ACCOUNT_LINE];
    new verifyPassword[MAX_ACCOUNT_PASSWORD];
    new verifyCanonical[MAX_ACCOUNT_NAME];
    new verifyGender[8], verifySkin;

    BuildAccountPath(username, path, sizeof(path));
    if (fexist(path) || GetPhoneAccountCount(phone) >= 3) return false;

    getdate(year, month, day);
    gettime(hour, minute, second);
    format(dateString, sizeof(dateString), "%04d/%02d/%02d", year, month, day);
    format(timeString, sizeof(timeString), "%02d:%02d", hour, minute);

    handle = fopen(path, io_write);
    if (!handle) return false;

    format(line, sizeof(line), "Username=%s", username);
    fwrite(handle, line); fputchar(handle, '\r', false); fputchar(handle, '\n', false);
    format(line, sizeof(line), "Password=%s", password);
    fwrite(handle, line); fputchar(handle, '\r', false); fputchar(handle, '\n', false);
    format(line, sizeof(line), "RegisterDate=%s", dateString);
    fwrite(handle, line); fputchar(handle, '\r', false); fputchar(handle, '\n', false);
    format(line, sizeof(line), "RegisterTime=%s", timeString);
    fwrite(handle, line); fputchar(handle, '\r', false); fputchar(handle, '\n', false);
    format(line, sizeof(line), "Phone=%s", phone);
    fwrite(handle, line); fputchar(handle, '\r', false); fputchar(handle, '\n', false);
    format(line, sizeof(line), "Gender=%s", gender);
    fwrite(handle, line); fputchar(handle, '\r', false); fputchar(handle, '\n', false);
    format(line, sizeof(line), "Skin=%d", skinid);
    fwrite(handle, line); fputchar(handle, '\r', false); fputchar(handle, '\n', false);
    fclose(handle);

    if (!LoadAccountPassword(username, verifyCanonical, sizeof(verifyCanonical),
        verifyPassword, sizeof(verifyPassword), verifyGender, sizeof(verifyGender), verifySkin) ||
        strcmp(verifyPassword, password, false) ||
        strcmp(verifyGender, gender, true) || verifySkin != skinid)
    {
        fremove(path);
        return false;
    }

    if (!AppendPhoneRegistry(phone, username))
    {
        fremove(path);
        return false;
    }
    return true;
}

stock bool:SavePlayerGender(playerid, const gender[], skinid)
{
    new path[64];
    new File:handle;
    new line[MAX_ACCOUNT_LINE];
    new lineCount = 0;
    new bool:genderWritten = false;
    new bool:skinWritten = false;
    new verifyCanonical[MAX_ACCOUNT_NAME];
    new verifyPassword[MAX_ACCOUNT_PASSWORD];
    new verifyGender[8];
    new verifySkin;

    BuildAccountPath(gCanonicalName[playerid], path, sizeof(path));
    if (!fexist(path))
        return false;

    handle = fopen(path, io_read);
    if (!handle)
        return false;

    while (fread(handle, line, sizeof(line)))
    {
        StripLineEnding(line);
        if (!strcmp(line, "Gender=", false, 7))
        {
            if (!genderWritten && lineCount < sizeof(gAccountRewriteLines))
            {
                format(gAccountRewriteLines[lineCount++], MAX_ACCOUNT_LINE, "Gender=%s", gender);
                genderWritten = true;
            }
            continue;
        }
        if (!strcmp(line, "Skin=", false, 5))
        {
            if (!skinWritten && lineCount < sizeof(gAccountRewriteLines))
            {
                format(gAccountRewriteLines[lineCount++], MAX_ACCOUNT_LINE, "Skin=%d", skinid);
                skinWritten = true;
            }
            continue;
        }
        if (lineCount >= sizeof(gAccountRewriteLines))
        {
            fclose(handle);
            return false;
        }
        format(gAccountRewriteLines[lineCount++], MAX_ACCOUNT_LINE, "%s", line);
    }
    fclose(handle);

    if (!genderWritten)
    {
        if (lineCount >= sizeof(gAccountRewriteLines)) return false;
        format(gAccountRewriteLines[lineCount++], MAX_ACCOUNT_LINE, "Gender=%s", gender);
    }
    if (!skinWritten)
    {
        if (lineCount >= sizeof(gAccountRewriteLines)) return false;
        format(gAccountRewriteLines[lineCount++], MAX_ACCOUNT_LINE, "Skin=%d", skinid);
    }

    handle = fopen(path, io_write);
    if (!handle)
        return false;
    for (new i = 0; i < lineCount; i++)
    {
        fwrite(handle, gAccountRewriteLines[i]);
        fputchar(handle, '\r', false);
        fputchar(handle, '\n', false);
    }
    fclose(handle);

    if (!LoadAccountPassword(gCanonicalName[playerid], verifyCanonical, sizeof(verifyCanonical),
        verifyPassword, sizeof(verifyPassword), verifyGender, sizeof(verifyGender), verifySkin))
        return false;

    if (strcmp(verifyGender, gender, true) || verifySkin != skinid)
        return false;

    return true;
}

// ------------------------------------------------------------
// Player connection and account flow
// ------------------------------------------------------------

public OnPlayerConnect(playerid)
{
    new playerName[MAX_PLAYER_NAME + 1];
    new canonicalName[MAX_ACCOUNT_NAME];
    new accountPath[64];

    gPlayerAuthenticated[playerid] = false;
    gPlayerBusy[playerid] = false;
    gIsNewRegistration[playerid] = false;
    gLoginAttempts[playerid] = 0;
    gCanonicalName[playerid][0] = '\0';
    gPlayerPassword[playerid][0] = '\0';
    format(gPlayerGender[playerid], 8, "Pending");
    gPlayerSkin[playerid] = 0;
    gPendingPassword[playerid][0] = '\0';
    gPhoneNumber[playerid][0] = '\0';
    ReleasePhoneReservation(playerid);
    gSmsAttempts[playerid] = 0;
    gSmsExpiryTimer[playerid] = 0;
    gPhoneVerified[playerid] = false;
    gSmsRequestPending[playerid] = false;
    gSmsVerifyPending[playerid] = false;
    gSmsExpired[playerid] = false;
    gOTPySendRequestId[playerid] = 0;
    gOTPyVerifyRequestId[playerid] = 0;

    GetPlayerName(playerid, playerName, sizeof(playerName));

    // Keep the player out of gameplay until registration/login succeeds.
    TogglePlayerSpectating(playerid, true);

    if (!IsValidUsername(playerName))
    {
        ShowInvalidUsername(playerid);
        return 1;
    }

    BuildAccountPath(playerName, accountPath, sizeof(accountPath));

    if (fexist(accountPath))
    {
        if (!LoadAccountPassword(playerName, canonicalName, sizeof(canonicalName),
            gPlayerPassword[playerid], MAX_ACCOUNT_PASSWORD,
            gPlayerGender[playerid], sizeof(gPlayerGender[]), gPlayerSkin[playerid]))
        {
            ShowInvalidUsername(playerid);
            return 1;
        }

        format(gCanonicalName[playerid], MAX_ACCOUNT_NAME, "%s", canonicalName);
        ShowLoginDialog(playerid);
    }
    else
    {
        format(gCanonicalName[playerid], MAX_ACCOUNT_NAME, "%s", playerName);
        if (GetRegCooldownRemain(playerName) > 0)
        {
            ShowRegistrationCooldownDialog(playerid);
            return 1;
        }
        ShowRegisterDialog(playerid);
    }

    return 1;
}

public OnDialogResponse(playerid, dialogid, response, listitem, inputtext[])
{
    if (dialogid == DIALOG_REGISTER)
    {
        if (!response)
        {
            ReleasePhoneReservation(playerid);
            Kick(playerid);
            return 1;
        }

        if (gPlayerBusy[playerid])
            return 1;

        if (inputtext[0] == '\0')
        {
            ShowRegisterDialog(playerid);
            return 1;
        }

        if (!IsValidPassword(inputtext))
        {
            ShowRegisterDialog(playerid);
            return 1;
        }

        format(gPendingPassword[playerid], MAX_ACCOUNT_PASSWORD, "%s", inputtext);
        gIsNewRegistration[playerid] = true;
        ShowPhoneDialog(playerid);
        return 1;
    }

    if (dialogid == DIALOG_LOGIN)
    {
        if (!response)
        {
            Kick(playerid);
            return 1;
        }

        if (inputtext[0] == '\0')
        {
            ShowLoginDialog(playerid);
            return 1;
        }

        if (strcmp(inputtext, gPlayerPassword[playerid], false))
        {
            gLoginAttempts[playerid]++;

            if (gLoginAttempts[playerid] >= 3)
            {
                ShowTooManyAttempts(playerid);
                return 1;
            }

            ShowLoginDialog(playerid, "رمز عبور واردشده اشتباه است، لطفاً دوباره تلاش کنید.");
            return 1;
        }

        gPlayerAuthenticated[playerid] = true;

        if (!strcmp(gPlayerGender[playerid], "Pending", true))
        {
            gIsNewRegistration[playerid] = false;
            ShowGenderDialog(playerid);
            return 1;
        }

        ShowLoginSuccess(playerid);
        return 1;
    }

    if (dialogid == DIALOG_GENDER)
    {
        if (gPlayerBusy[playerid] ||
            (!gPlayerAuthenticated[playerid] && !(gIsNewRegistration[playerid] && gPhoneVerified[playerid])))
            return 1;

        gPlayerBusy[playerid] = true;

        if (response)
        {
            format(gPlayerGender[playerid], sizeof(gPlayerGender[]), "Male");
            gPlayerSkin[playerid] = 59;
        }
        else
        {
            format(gPlayerGender[playerid], sizeof(gPlayerGender[]), "Female");
            gPlayerSkin[playerid] = 193;
        }

        if (gIsNewRegistration[playerid])
        {
            new accountPath[64];
            BuildAccountPath(gCanonicalName[playerid], accountPath, sizeof(accountPath));
            if (fexist(accountPath) || !gPhoneVerified[playerid] ||
                !SaveNewAccount(gCanonicalName[playerid], gPendingPassword[playerid],
                    gPhoneNumber[playerid], gPlayerGender[playerid], gPlayerSkin[playerid]))
            {
                format(gPlayerGender[playerid], sizeof(gPlayerGender[]), "Pending");
                gPlayerSkin[playerid] = 0;
                gPlayerBusy[playerid] = false;
                ReleasePhoneReservation(playerid);
                Kick(playerid);
                return 1;
            }
            format(gPlayerPassword[playerid], MAX_ACCOUNT_PASSWORD, "%s", gPendingPassword[playerid]);
            gPlayerAuthenticated[playerid] = true;
            gPendingPassword[playerid][0] = '\0';
            ReleasePhoneReservation(playerid);
        }
        else if (!SavePlayerGender(playerid, gPlayerGender[playerid], gPlayerSkin[playerid]))
        {
            format(gPlayerGender[playerid], sizeof(gPlayerGender[]), "Pending");
            gPlayerSkin[playerid] = 0;
            gPlayerBusy[playerid] = false;
            ShowGenderDialog(playerid);
            return 1;
        }

        gPlayerBusy[playerid] = false;
        if (gIsNewRegistration[playerid])
            ShowRegisterSuccess(playerid);
        else
            ShowLoginSuccess(playerid);
        return 1;
    }

    if (dialogid == DIALOG_PHONE)
    {
        if (!response) { ReleasePhoneReservation(playerid); Kick(playerid); return 1; }
        if (gSmsRequestPending[playerid] || gSmsVerifyPending[playerid]) return 1;
        if (!IsValidIranPhone(inputtext))
        {
            ShowPhoneDialog(playerid);
            return 1;
        }
        new phoneCount = GetPhoneAccountCount(inputtext);
        if (phoneCount < 0)
        {
            ShowPhoneDialog(playerid);
            return 1;
        }
        if (phoneCount + GetPhoneReservationCount(inputtext, playerid) >= 3)
        {
            ShowPhoneLimitDialog(playerid);
            return 1;
        }
        format(gPhoneNumber[playerid], sizeof(gPhoneNumber[]), "%s", inputtext);
        ReservePhoneNumber(playerid, inputtext);
        gSmsExpired[playerid] = false;
        SendOTPyCode(playerid);
        return 1;
    }
    if (dialogid == DIALOG_PHONE_LIMIT)
    {
        ShowPhoneDialog(playerid);
        return 1;
    }
    if (dialogid == DIALOG_SMS_CODE)
    {
        if (!response)
        {
            if (gSmsExpiryTimer[playerid]) { KillTimer(gSmsExpiryTimer[playerid]); gSmsExpiryTimer[playerid] = 0; }
            gSmsExpired[playerid] = false;
            ReleasePhoneReservation(playerid);
            ShowPhoneDialog(playerid);
            return 1;
        }
        if (gSmsVerifyPending[playerid]) return 1;
        if (gSmsExpired[playerid]) { ShowSmsExpiredDialog(playerid); return 1; }
        if (!IsSixDigitCode(inputtext))
        {
            ShowSmsCodeDialog(playerid);
            return 1;
        }
        VerifyOTPyCode(playerid, inputtext);
        return 1;
    }
    if (dialogid == DIALOG_SMS_WRONG) { ShowSmsCodeDialog(playerid); return 1; }
    if (dialogid == DIALOG_SMS_ATTEMPTS) { ReleasePhoneReservation(playerid); Kick(playerid); return 1; }
    if (dialogid == DIALOG_REGISTRATION_COOLDOWN) { Kick(playerid); return 1; }
    if (dialogid == DIALOG_PHONE_SUCCESS)
    {
        if (response) { ShowGenderDialog(playerid); return 1; }
        ReleasePhoneReservation(playerid);
        Kick(playerid);
        return 1;
    }
    if (dialogid == DIALOG_SMS_EXPIRED)
    {
        if (gSmsExpiryTimer[playerid]) { KillTimer(gSmsExpiryTimer[playerid]); gSmsExpiryTimer[playerid] = 0; }
        gSmsExpired[playerid] = false;
        gPhoneVerified[playerid] = false;
        gPhoneNumber[playerid][0] = '\0';
        ReleasePhoneReservation(playerid);
        ShowPhoneDialog(playerid);
        return 1;
    }

    if (dialogid == DIALOG_INVALID_USERNAME)
    {
        Kick(playerid);
        return 1;
    }

    if (dialogid == DIALOG_TOO_MANY_ATTEMPTS)
    {
        Kick(playerid);
        return 1;
    }

    if (dialogid == DIALOG_REGISTER_SUCCESS || dialogid == DIALOG_LOGIN_SUCCESS)
    {
        if (!response)
        {
            if (dialogid == DIALOG_REGISTER_SUCCESS)
                ShowRegisterSuccess(playerid);
            else
                ShowLoginSuccess(playerid);
            return 1;
        }

        gIsNewRegistration[playerid] = false;
        EnterGame(playerid);
        return 1;
    }

    return 0;
}

// ------------------------------------------------------------
// Game entry
// The selected gender determines the saved character skin.
// ------------------------------------------------------------

stock EnterGame(playerid)
{
    if (!IsPlayerConnected(playerid) || !gPlayerAuthenticated[playerid])
        return 0;

   SetSpawnInfo(playerid, 0, gPlayerSkin[playerid],
    1153.9789, -1770.2596, 16.5938, 357.9884,
    0, 0, 0, 0, 0, 0);
    TogglePlayerSpectating(playerid, false);
    SpawnPlayer(playerid);
    return 1;
}

stock bool:IsOTPyVerifiedResponse(const response[], bool:expectedVerified)
{
    if (expectedVerified)
    {
        return (strfind(response, "\"verified\":true", true) != -1 ||
            strfind(response, "\"verified\": true", true) != -1);
    }

    return (strfind(response, "\"verified\":false", true) != -1 ||
        strfind(response, "\"verified\": false", true) != -1);
}

forward OnOTPySendResponse(index, response[], status, error);
public OnOTPySendResponse(index, response[], status, error)
{
    new playerid = -1;
    for (new i = 0; i < MAX_PLAYERS; i++)
    {
        if (gOTPySendRequestId[i] == index)
        {
            playerid = i;
            break;
        }
    }
    if (playerid == -1) return 1;
    gOTPySendRequestId[playerid] = 0;
    gSmsRequestPending[playerid] = false;
    printf("[OTPY] SEND | Player:%d HTTP:%d Error:%d | %s", playerid, status, error, response);
    if (!IsPlayerConnected(playerid) || !gIsNewRegistration[playerid]) return 1;
    if (error == HTTPS_ERROR_NONE && status >= 200 && status < 300)
    {
        gSmsExpired[playerid] = false;
        gSmsExpiryTimer[playerid] = SetTimerEx("ExpireMobileCode", 300000, false, "i", playerid);
        ShowSmsCodeDialog(playerid);
    }
    else
    {
        ReleasePhoneReservation(playerid);
        ShowPhoneDialog(playerid);
    }
    return 1;
}

forward OnOTPyVerifyResponse(index, response[], status, error);
public OnOTPyVerifyResponse(index, response[], status, error)
{
    new playerid = -1;
    for (new i = 0; i < MAX_PLAYERS; i++)
    {
        if (gOTPyVerifyRequestId[i] == index)
        {
            playerid = i;
            break;
        }
    }
    if (playerid == -1) return 1;
    gOTPyVerifyRequestId[playerid] = 0;
    gSmsVerifyPending[playerid] = false;
    printf("[OTPY] VERIFY | Player:%d HTTP:%d Error:%d | %s", playerid, status, error, response);
    if (!IsPlayerConnected(playerid) || !gIsNewRegistration[playerid]) return 1;
    if (gSmsExpired[playerid])
    {
        ShowSmsExpiredDialog(playerid);
    }
    else if (error == HTTPS_ERROR_NONE && IsOTPyVerifiedResponse(response, true))
    {
        gPhoneVerified[playerid] = true;
        gSmsExpired[playerid] = false;
        if (gSmsExpiryTimer[playerid]) { KillTimer(gSmsExpiryTimer[playerid]); gSmsExpiryTimer[playerid] = 0; }
        ShowPhoneSuccessDialog(playerid);
    }
    else if (error == HTTPS_ERROR_NONE && IsOTPyVerifiedResponse(response, false))
    {
        gSmsAttempts[playerid]++;
        if (gSmsAttempts[playerid] >= 3)
        {
            ReleasePhoneReservation(playerid);
            if (!SaveRegistrationCooldown(gCanonicalName[playerid]))
                printf("[OTPY] ERROR: Could not save registration cooldown for %s", gCanonicalName[playerid]);
            ShowSmsAttemptsDialog(playerid);
        }
        else
        {
            ShowSmsWrongDialog(playerid);
        }
    }
    else
    {
        ReleasePhoneReservation(playerid);
        ShowPhoneDialog(playerid);
    }
    return 1;
}

public OnPlayerText(playerid, text[])
{
    if (!gPlayerAuthenticated[playerid])
        return 0;

    return 1;
}

public OnPlayerRequestClass(playerid, classid)
{
    if (!gPlayerAuthenticated[playerid])
        return 0;

    return 1;
}

public OnPlayerRequestSpawn(playerid)
{
    if (!gPlayerAuthenticated[playerid])
        return 0;

    return 1;
}

public OnPlayerSpawn(playerid)
{
    if (!gPlayerAuthenticated[playerid])
    {
        TogglePlayerSpectating(playerid, true);
        return 1;
    }

    return 1;
}

public OnPlayerDisconnect(playerid, reason)
{
    ReleasePhoneReservation(playerid);
    gPlayerAuthenticated[playerid] = false;
    gPlayerBusy[playerid] = false;
    gIsNewRegistration[playerid] = false;
    gLoginAttempts[playerid] = 0;
    gCanonicalName[playerid][0] = '\0';
    gPlayerPassword[playerid][0] = '\0';
    gPlayerGender[playerid][0] = '\0';
    gPlayerSkin[playerid] = 0;
    gPendingPassword[playerid][0] = '\0';
    gPhoneNumber[playerid][0] = '\0';
    gSmsAttempts[playerid] = 0;
    gPhoneVerified[playerid] = false;
    gSmsRequestPending[playerid] = false;
    gSmsVerifyPending[playerid] = false;
    gSmsExpired[playerid] = false;
    gOTPySendRequestId[playerid] = 0;
    gOTPyVerifyRequestId[playerid] = 0;
    if (gSmsExpiryTimer[playerid])
    {
        KillTimer(gSmsExpiryTimer[playerid]);
        gSmsExpiryTimer[playerid] = 0;
    }
    return 1;
}
