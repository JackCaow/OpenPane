/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 *
 * Adapted from LibreOffice Android's Document.java under MPL-2.0.
 * https://github.com/LibreOffice/core/tree/libreoffice-26.2.7.3/android/Bootstrap/src/org/libreoffice/kit
 */
package org.libreoffice.kit;

import java.nio.ByteBuffer;

public final class Document {
    public static final int TYPE_DRAWING = 3; // LOK_DOCTYPE_DRAWING
    // The native adapter looks up this field by name.
    private final ByteBuffer handle;

    Document(ByteBuffer handle) {
        this.handle = handle;
    }

    public native void initializeForRendering();
    private native int getDocumentTypeNative();

    public int getDocumentType() {
        return getDocumentTypeNative();
    }
    public native int getParts();
    public native String getPartPageRectangles();
    public native String getCommandValues(String command);
    public native String getPartName(int index);
    public native void setPart(int index);
    public native long getDocumentWidth();
    public native long getDocumentHeight();
    public native void paintTileNative(ByteBuffer buffer, int pixelWidth, int pixelHeight,
        int twipX, int twipY, int twipWidth, int twipHeight);
    public native void destroy();
}
