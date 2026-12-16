/* Packaged MMI translations. No changes to Audi's lang_data.zip.
 * Copyright (c) 2026; SPDX-License-Identifier: GPL-3.0-or-later */
package com.luka.carplay.connectivity;

import java.io.InputStream;
import java.util.Hashtable;
import java.util.Properties;

public final class SettingsTexts {
    private static final Hashtable cache = new Hashtable();
    private static final String[] LANGUAGES = {"en", "de", "ru", "uk", "es", "fr", "it", "nl", "pl", "pt", "cs", "tr"};

    private SettingsTexts() {}

    public static synchronized String get(String locale, String key) {
        String language = language(locale);
        String text = table(language).getProperty(key);
        if (text == null) text = table("en").getProperty(key);
        return text == null ? key : text;
    }

    static String language(String locale) {
        if (locale == null) return "en";
        locale = locale.replace('-', '_');
        int end = locale.indexOf('_');
        String language = end < 0 ? locale : locale.substring(0, end);
        if ("zh".equalsIgnoreCase(language)) {
            // An explicit script takes precedence over the region (e.g. zh-Hans-TW).
            String tag = locale.substring(end + 1);
            int next = tag.indexOf('_');
            if (next >= 0) tag = tag.substring(0, next);
            if ("HK".equalsIgnoreCase(tag) || "TW".equalsIgnoreCase(tag) || "Hant".equalsIgnoreCase(tag))
                return "zh_HK";
            return "zh";
        }
        // Compare tags without relying on the current locale; return only packaged resource names.
        for (int i = 0; i < LANGUAGES.length; i++) if (LANGUAGES[i].equalsIgnoreCase(language)) return LANGUAGES[i];
        return "en";
    }

    private static Properties table(String language) {
        Properties p = (Properties) cache.get(language);
        if (p != null) return p;
        p = new Properties();
        InputStream in =
                SettingsTexts.class.getResourceAsStream("/com/luka/carplay/connectivity/" + language + ".properties");
        try {
            if (in != null) p.load(in);
        } catch (java.io.IOException e) {
            /* fall back to English */
        } finally {
            if (in != null)
                try {
                    in.close();
                } catch (java.io.IOException e) {
                }
        }
        cache.put(language, p);
        return p;
    }
}
