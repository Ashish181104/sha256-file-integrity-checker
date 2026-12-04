
#### PRECOMPUTE=1, buffer/ROM = distributed (default)

| Module | LUT | FF | CARRY4 | MUXF7/F8 | RAM32M | RAMB18E1 |
|---|---:|---:|---:|---:|---:|---:|
| `block_controller` | 11 | 6 | 0 | 0/0 | 0 | 0 |
| `message_buffer` | 0 | 32 | 0 | 0/0 | 6 | 0 |
| `sha256_constants_rom` | 32 | 32 | 0 | 0/0 | 0 | 0 |
| `sha256_padding_engine` | 58 | 104 | 10 | 3/1 | 0 | 0 |
| `sha256_round_function` | 222 | 0 | 24 | 62/0 | 0 | 0 |
| `digest_comparator` | 138 | 257 | 0 | 146/73 | 0 | 0 |
| `file_input_controller` | 6 | 1 | 0 | 0/0 | 0 | 0 |
| `sha256_compression_state` | 320 | 320 | 8 | 0/0 | 0 | 0 |
| `sha256_final_accumulator` | 256 | 256 | 64 | 0/0 | 0 | 0 |
| `sha256_message_schedule` | 193 | 64 | 8 | 2/1 | 16 | 0 |
| `sha256_round_controller` | 29 | 10 | 6 | 0/0 | 0 | 0 |
| `status_controller` | 8 | 5 | 0 | 0/0 | 0 | 0 |
| **Total (hierarchical)** | 1273 | 1087 | 120 | 213/75 | 22 | 0 |

#### PRECOMPUTE=0 (baseline), distributed

| Module | LUT | FF | CARRY4 | MUXF7/F8 | RAM32M | RAMB18E1 |
|---|---:|---:|---:|---:|---:|---:|
| `block_controller` | 11 | 6 | 0 | 0/0 | 0 | 0 |
| `message_buffer` | 0 | 32 | 0 | 0/0 | 6 | 0 |
| `sha256_constants_rom` | 32 | 32 | 0 | 0/0 | 0 | 0 |
| `sha256_padding_engine` | 58 | 104 | 10 | 3/1 | 0 | 0 |
| `sha256_round_function` | 374 | 0 | 24 | 0/0 | 0 | 0 |
| `digest_comparator` | 138 | 257 | 0 | 146/73 | 0 | 0 |
| `file_input_controller` | 6 | 1 | 0 | 0/0 | 0 | 0 |
| `sha256_compression_state` | 320 | 320 | 8 | 0/0 | 0 | 0 |
| `sha256_final_accumulator` | 256 | 256 | 64 | 0/0 | 0 | 0 |
| `sha256_message_schedule` | 193 | 64 | 8 | 2/1 | 16 | 0 |
| `sha256_round_controller` | 29 | 10 | 6 | 0/0 | 0 | 0 |
| `status_controller` | 8 | 5 | 0 | 0/0 | 0 | 0 |
| **Total (hierarchical)** | 1425 | 1087 | 120 | 151/75 | 22 | 0 |

#### PRECOMPUTE=1, buffer/ROM = block

| Module | LUT | FF | CARRY4 | MUXF7/F8 | RAM32M | RAMB18E1 |
|---|---:|---:|---:|---:|---:|---:|
| `block_controller` | 11 | 6 | 0 | 0/0 | 0 | 0 |
| `message_buffer` | 0 | 0 | 0 | 0/0 | 0 | 1 |
| `sha256_constants_rom` | 0 | 0 | 0 | 0/0 | 0 | 1 |
| `sha256_padding_engine` | 58 | 104 | 10 | 3/1 | 0 | 0 |
| `sha256_round_function` | 222 | 0 | 24 | 62/0 | 0 | 0 |
| `digest_comparator` | 138 | 257 | 0 | 146/73 | 0 | 0 |
| `file_input_controller` | 6 | 1 | 0 | 0/0 | 0 | 0 |
| `sha256_compression_state` | 320 | 320 | 8 | 0/0 | 0 | 0 |
| `sha256_final_accumulator` | 256 | 256 | 64 | 0/0 | 0 | 0 |
| `sha256_message_schedule` | 193 | 64 | 8 | 2/1 | 16 | 0 |
| `sha256_round_controller` | 29 | 10 | 6 | 0/0 | 0 | 0 |
| `status_controller` | 8 | 5 | 0 | 0/0 | 0 | 0 |
| **Total (hierarchical)** | 1241 | 1023 | 120 | 213/75 | 16 | 2 |
