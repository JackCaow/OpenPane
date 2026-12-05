/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 *
 * Adapted from LibreOffice Android's Office.java under MPL-2.0.
 * https://github.com/LibreOffice/core/tree/libreoffice-26.2.7.3/android/Bootstrap/src/org/libreoffice/kit
 */
package org.libreoffice.kit;

import java.nio.ByteBuffer;

public final class Office {
    // The native adapter looks up this field by name.
    private final ByteBuffer handle;

    Office(ByteBuffer handle) {
        this.handle = handle;
    }

    public Document open(String url) {
        ByteBuffer document = documentLoadNative(url);
        return document == null ? null : new Document(document);
    }

    private native ByteBuffer documentLoadNative(String url);
}
