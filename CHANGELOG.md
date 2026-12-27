# Changelog

## 0.7.1 · Build 9

- Recognize delivery names, US phone formats, wrapped US addresses, SSNs and routing fields.
- Use nearby line labels to classify a wrapped verification code and keep the rest of the sentence visible.
- Handle OCR punctuation variants in service credentials and reduce false positives in example documentation.
- Preserve the existing UI and optional local model. Added English regression cases without shipping private fixtures.

## 0.7 · Build 8

- Added credential, address and multiline detection across chat, code, browser and document screenshots.
- Added Chinese and English fallback data, local contrast preprocessing and table line filtering.
- Added an export warning for visible credentials found by the local vision model.
- Added tests for wrapped codes, private key blocks, address continuation, coordinate scaling and benign controls.
- Kept the capture, review and copy workflow unchanged.

## 0.6 · Build 7

- Imported the existing native app, optional local scene analysis and synthetic examples as a baseline.
