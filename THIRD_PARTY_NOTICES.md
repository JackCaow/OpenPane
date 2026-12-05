# Third-party notices

## LibreOfficeKit

The preview modules integrate LibreOfficeKit 26.2.7.3. See [LibreOffice licensing](https://www.libreoffice.org/licenses/), its [source tag](https://github.com/LibreOffice/core/tree/libreoffice-26.2.7.3), and the [MPL 2.0 license text](scripts/libreofficekit-MPL-2.0.txt). The Android JNI classes under `org/libreoffice/kit` are adapted from LibreOffice Android. Their source files identify the upstream origin and license.

The source runtime build applies the patches in `scripts/`. `build-ios-office-runtime.sh` also applies iOS-specific source edits. `libreoffice_preview_config.py` applies the preview policy to the staged registry. Keep these inputs and the matching upstream source available when distributing builds that include the runtime. The runtime includes dependencies and resources under their own licenses. Use the notices for the exact runtime build.

The source-build preparation scripts copy LibreOffice's generated license and notice files into the Android and iOS runtime resources. These files describe the third-party components selected by each build. The pinned Android Viewer build has [corresponding source](https://f-droid.org/repo/org.documentfoundation.libreoffice_135_src.tar.gz) and a [build log](https://f-droid.org/repo/org.documentfoundation.libreoffice_135.log.gz).

## Bundled fonts

The source builds package Liberation 2.1.5 under the SIL Open Font License and Liberation Sans Narrow 1.07.6 under the Liberation Font License (GPL version 2 with font exceptions). The Narrow release provides its editable font sources and license files alongside the compiled fonts. See [Liberation 2.1.5](https://github.com/liberationfonts/liberation-fonts/releases/tag/2.1.5) and [Liberation Sans Narrow 1.07.6](https://github.com/liberationfonts/liberation-sans-narrow/releases/tag/1.07.6).

## Samples

The bundled examples are original files from the earlier DimRemote preview
acceptance set. Their names identify the source documents:

- **Insolvency Service Annual Report and Accounts 2023–2024** (DOCX and PDF) — [GOV.UK](https://www.gov.uk/government/publications/insolvency-service-annual-report-and-accounts-2023-2024).
- **Sales dashboard** (XLSX) — Microsoft Excel sample.
- **The Imaging X-ray Polarimetry Explorer** (PPTX) — Martin C. Weisskopf, NASA Marshall Space Flight Center. [NASA presentation reference](https://science.nasa.gov/wp-content/uploads/2023/04/WeisskopfIXPE.pdf).
