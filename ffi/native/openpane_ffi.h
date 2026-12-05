#ifndef OPENPANE_FFI_H
#define OPENPANE_FFI_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct OpenPaneDocument OpenPaneDocument;
typedef OpenPaneDocument OpenPanePdf;

// All document coordinates are twips. Part indices are zero-based.
OpenPaneDocument* op_open_document(const char* absolute_path);
int32_t op_document_part_count(const OpenPaneDocument* document);
int32_t op_document_part_size(OpenPaneDocument* document, int32_t part, int32_t* width_and_height);
int32_t op_render_tile(OpenPaneDocument* document, int32_t part, int32_t left, int32_t top,
                       int32_t width, int32_t height, int32_t pixel_width,
                       int32_t pixel_height, uint8_t* rgba, int32_t capacity);
// Returned metadata is UTF-8 and must be released with op_free_text.
char* op_word_page_rectangles(OpenPaneDocument* document);
char* op_workbook_part_info(OpenPaneDocument* document, int32_t part);
char* op_sheet_headers(OpenPaneDocument* document, int32_t part, int32_t left, int32_t top,
                       int32_t width, int32_t height, int32_t pixel_width, int32_t pixel_height);
void op_free_text(char* text);
void op_close_document(OpenPaneDocument* document);

// All document coordinates are twips. Indices are zero-based.
OpenPanePdf* op_open_pdf(const char* absolute_path);
int32_t op_page_count(const OpenPanePdf* pdf);
int32_t op_page_size(OpenPanePdf* pdf, int32_t page, int32_t* width_and_height);
int32_t op_render_pdf(OpenPanePdf* pdf, int32_t page, int32_t left, int32_t top,
                      int32_t width, int32_t height, int32_t pixel_width,
                      int32_t pixel_height, uint8_t* rgba, int32_t capacity);
void op_close_pdf(OpenPanePdf* pdf);

#ifdef __cplusplus
}
#endif
#endif
