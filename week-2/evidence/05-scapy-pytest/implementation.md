# Stage 5: Scapy-Based ESP Analysis and pytest Validation

## 1. Objective

The objective of this stage was to automate ESP packet analysis using Scapy and validate the implementation using pytest.

The tasks performed were:

- Develop a reusable Python script to count ESP packets grouped by SPI from a PCAP file.
- Analyse the actual Stage 4 Child SA rekey capture.
- Create a small synthetic PCAP containing ESP packets with known SPIs and counts.
- Write a pytest test to verify the correctness of the packet-counting function.

## 2. Steps / Implementation

### Step 1: Environment Setup

Installed Scapy and pytest in the WSL Ubuntu environment.

Verified Scapy installation and used Python 3.10.12.

Installed pytest using:

```bash
sudo apt install python3-pytest -y
```

### Step 2: Scapy ESP Counter

Created:

`week-2/scripts/esp_spi_counter.py`

The script uses Scapy's `rdpcap()` function to read packets from a PCAP file.

It checks each packet for the ESP layer, extracts the SPI using `packet[ESP].spi`, and maintains a count for each SPI using Python's `Counter`.

The function `count_esp_packets_per_spi()` returns the packet counts grouped by SPI.

The script accepts a PCAP filename as a command-line argument, allowing it to analyse different captures.

Executed it against the Stage 4 capture:

```bash
python3 week-2/scripts/esp_spi_counter.py \
  week-2/captures/stage-4-child-sa-rekey.pcap
```

### Step 3: Cross-Validation with TShark

Compared the total number of ESP packets reported by Scapy with TShark.

```bash
tshark -r week-2/captures/stage-4-child-sa-rekey.pcap \
  -Y esp -T fields -e esp.spi | wc -l
```

### Step 4: Creating a Test PCAP

Created a synthetic PCAP fixture using Scapy and saved it at:

`week-2/tests/fixtures/esp_spi_test.pcap`

The fixture contains five ESP packets with two different SPIs:

| SPI | Expected packet count |
|---|---:|
| 0x11111111 | 2 |
| 0x22222222 | 3 |
| Total | 5 |

The packets were constructed with IP and ESP layers, different sequence numbers, and dummy payloads.

This controlled capture provides known expected results for testing the counter.

### Step 5: pytest Test

Created:

`week-2/tests/test_esp_spi_counter.py`

The test imports the counter function from the script and executes it against the synthetic PCAP fixture.

The test contains assertions to verify:

- SPI `0x11111111` has exactly 2 packets.
- SPI `0x22222222` has exactly 3 packets.
- The total number of ESP packets is 5.
- There are exactly 2 unique SPIs.

Executed the test using:

```bash
python3 -m pytest -v week-2/tests/test_esp_spi_counter.py
```

## 3. Observations / Outputs

### Real Stage 4 Capture Analysis

Scapy successfully analysed the Stage 4 capture and identified six unique SPIs.

| SPI | ESP packet count |
|---|---:|
| 0xc0f40b88 | 6 |
| 0xc5034e66 | 111 |
| 0xc57193a8 | 6 |
| 0xcc0d87b3 | 111 |
| 0xcc8c6945 | 89 |
| 0xcd3891d8 | 89 |
| **Total** | **412** |

The capture contained 424 packets in total, of which 412 were ESP packets.

TShark independently reported 412 ESP packets, matching the Scapy result.

### Test Fixture Analysis

The synthetic PCAP contained:

- 2 packets with SPI `0x11111111`.
- 3 packets with SPI `0x22222222`.
- 5 ESP packets in total.

Scapy successfully identified all five packets and their corresponding SPIs.

### pytest Result

The test was executed successfully:

```text
collected 1 item

week-2/tests/test_esp_spi_counter.py::test_esp_packets_per_spi PASSED

1 passed
```

All four assertions passed, confirming that the counter produced the expected results for the test fixture.

## 4. Issues Faced & Fixes

### Issue 1: pytest was not installed

**Problem:** Running `python3 -m pytest --version` initially returned `No module named pytest`.

**Fix:** Installed pytest using:

```bash
sudo apt update
sudo apt install python3-pytest -y
```

Verified the installation with `python3 -m pytest --version`.

### Issue 2: Importing the script from the test file

**Problem:** The project directory is named `week-2`, which contains a hyphen and cannot be used directly as a normal Python package import path.

**Fix:** Used Python's `importlib.util` to load `esp_spi_counter.py` directly from its file path. Used `pathlib` to construct paths to the script and test fixture.

### Issue 3: Correcting the project root path

**Problem:** The initial parent-directory calculation pointed one level above the project root.

**Fix:** Changed `Path(__file__).resolve().parents[3]` to `Path(__file__).resolve().parents[2]`, correctly locating the `Tulip-Practice` project root.

## 5. Screenshots

The following screenshots provide evidence of the Scapy implementation and its pytest validation.

| Screenshot | Description |
|---|---|
| `01-scapy-real-capture.png` | Execution of the Scapy ESP counter on the Stage 4 rekey capture, showing six unique SPIs and 412 ESP packets. |
| `02-pytest-fixture-contents.png` | Contents of the synthetic test PCAP, showing five ESP packets with two known SPIs and their sequence numbers. |
| `03-pytest-success.png` | Successful pytest execution showing that the ESP packet-counting test passed. |

All screenshots are stored in:

`week-2/evidence/05-scapy-pytest/`

## 6. Conclusion

Successfully developed and tested a reusable Scapy-based ESP packet counter.

The script analysed the actual Stage 4 capture, identified six unique SPIs, and counted 412 ESP packets. Its total matched the independent TShark count.

A separate synthetic PCAP fixture was created to test the implementation using known packet counts. The pytest test passed with all assertions satisfied.

This stage establishes a basic automated validation capability for ESP traffic analysis, complementing the manual PCAP inspection performed in the earlier stages.