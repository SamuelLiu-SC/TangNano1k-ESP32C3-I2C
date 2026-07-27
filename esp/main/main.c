#include <stdio.h>
#include <stdint.h>
#include <inttypes.h>
#include "esp_log.h"
#include "esp_err.h"
#include "esp_timer.h"
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "driver/i2c_master.h"

#define I2C_MASTER_SDA_IO   8       // SDA GPIO pin
#define I2C_MASTER_SCL_IO   9       // SCL GPIO pin
#define I2C_MASTER_PORT     I2C_NUM_0
#define SLAVE_ADDR          0x42    // FPGA I2C slave address
#define I2C_RETRY_MAX       3       // Max retries for failed writes
#define I2C_SCL_SPEED_HZ    50000   // Lower speed for extra margin with soft I2C slave

#define REG_INPUT_AB        0x10    // Write A[15:8], A[7:0], B[15:8], B[7:0]
#define REG_PRODUCT         0x20    // Read product bytes P[31:24]..P[7:0]

static const char *TAG = "i2c_mul_16x16";

// Helper function to write with retry logic
static esp_err_t i2c_write_with_retry(i2c_master_dev_handle_t dev_handle, const uint8_t *data, size_t len)
{
    for (int attempt = 0; attempt < I2C_RETRY_MAX; attempt++) {
        esp_err_t ret = i2c_master_transmit(dev_handle, data, len, -1);
        if (ret == ESP_OK) {
            return ESP_OK;
        }
        if (attempt < I2C_RETRY_MAX - 1) {
            vTaskDelay(pdMS_TO_TICKS(1));  // 1ms delay before retry
        }
    }
    return ESP_ERR_TIMEOUT;  // Return timeout after all retries exhausted
}

static esp_err_t i2c_read_with_retry(i2c_master_dev_handle_t dev_handle, uint8_t *data, size_t len)
{
    for (int attempt = 0; attempt < I2C_RETRY_MAX; attempt++) {
        esp_err_t ret = i2c_master_receive(dev_handle, data, len, -1);
        if (ret == ESP_OK) {
            return ESP_OK;
        }
        if (attempt < I2C_RETRY_MAX - 1) {
            vTaskDelay(pdMS_TO_TICKS(1));
        }
    }
    return ESP_ERR_TIMEOUT;
}

static esp_err_t read_reg_bytes(
    i2c_master_dev_handle_t dev_handle,
    uint8_t start_reg,
    uint8_t *data,
    size_t len)
{
    esp_err_t ret = i2c_write_with_retry(dev_handle, &start_reg, 1);
    if (ret != ESP_OK) {
        return ret;
    }
    return i2c_read_with_retry(dev_handle, data, len);
}

static esp_err_t read_product32(i2c_master_dev_handle_t dev_handle, uint32_t *product)
{
    uint8_t rd_data[4];

    esp_err_t ret = read_reg_bytes(dev_handle, REG_PRODUCT, rd_data, sizeof(rd_data));
    if (ret != ESP_OK) {
        return ret;
    }

    *product = ((uint32_t)rd_data[0] << 24) |
               ((uint32_t)rd_data[1] << 16) |
               ((uint32_t)rd_data[2] << 8) |
               (uint32_t)rd_data[3];
    return ESP_OK;
}

static esp_err_t read_product32_stable(i2c_master_dev_handle_t dev_handle, uint32_t *product)
{
    uint32_t p0 = 0;
    uint32_t p1 = 0;
    uint32_t p2 = 0;

    esp_err_t ret = read_product32(dev_handle, &p0);
    if (ret != ESP_OK) {
        return ret;
    }

    ret = read_product32(dev_handle, &p1);
    if (ret != ESP_OK) {
        return ret;
    }

    if (p0 == p1) {
        *product = p1;
        return ESP_OK;
    }

    ret = read_product32(dev_handle, &p2);
    if (ret != ESP_OK) {
        return ret;
    }

    if ((p1 == p2) || (p0 == p2)) {
        *product = p2;
        return ESP_OK;
    }

    return ESP_ERR_INVALID_RESPONSE;
}

static esp_err_t write_operands_verified(i2c_master_dev_handle_t dev_handle, uint16_t a, uint16_t b)
{
    uint8_t wr_data[5] = {
        REG_INPUT_AB,
        (uint8_t)((a >> 8) & 0xFF),
        (uint8_t)(a & 0xFF),
        (uint8_t)((b >> 8) & 0xFF),
        (uint8_t)(b & 0xFF)
    };
    uint8_t rb_data[4];

    for (int attempt = 0; attempt < I2C_RETRY_MAX; attempt++) {
        esp_err_t ret = i2c_write_with_retry(dev_handle, wr_data, sizeof(wr_data));
        if (ret != ESP_OK) {
            continue;
        }

        ret = read_reg_bytes(dev_handle, REG_INPUT_AB, rb_data, sizeof(rb_data));
        if (ret != ESP_OK) {
            continue;
        }

        if ((rb_data[0] == wr_data[1]) && (rb_data[1] == wr_data[2]) &&
            (rb_data[2] == wr_data[3]) && (rb_data[3] == wr_data[4])) {
            return ESP_OK;
        }
    }

    return ESP_ERR_INVALID_RESPONSE;
}

static void benchmark_fpga_vs_esp32(i2c_master_dev_handle_t dev_handle)
{
    const int fpga_iters = 200;
    const int esp_iters = 5000000;

    uint64_t fpga_total_us = 0;
    uint64_t fpga_min_us = 0;
    uint64_t fpga_max_us = 0;
    int fpga_ok = 0;

    uint16_t a = 0x1357;
    uint16_t b = 0x2468;

    ESP_LOGI(TAG, "Benchmark start: %d FPGA ops, %d ESP32 ops", fpga_iters, esp_iters);

    for (int i = 0; i < fpga_iters; i++) {
        uint32_t fpga_product = 0;
        uint32_t expected = (uint32_t)a * (uint32_t)b;

        uint64_t t0 = (uint64_t)esp_timer_get_time();
        esp_err_t ret = write_operands_verified(dev_handle, a, b);
        if (ret == ESP_OK) {
            ret = read_product32_stable(dev_handle, &fpga_product);
        }
        uint64_t dt_us = (uint64_t)esp_timer_get_time() - t0;

        if ((ret == ESP_OK) && (fpga_product == expected)) {
            fpga_total_us += dt_us;
            if ((fpga_ok == 0) || (dt_us < fpga_min_us)) {
                fpga_min_us = dt_us;
            }
            if (dt_us > fpga_max_us) {
                fpga_max_us = dt_us;
            }
            fpga_ok++;
        }

        a = (uint16_t)(a + 0x0111);
        b = (uint16_t)(b + 0x0103);
    }

    if (fpga_ok > 0) {
        uint64_t fpga_avg_us = fpga_total_us / (uint64_t)fpga_ok;
        ESP_LOGI(TAG,
                 "FPGA path: ok=%d/%d avg=%" PRIu64 " us min=%" PRIu64 " us max=%" PRIu64 " us",
                 fpga_ok,
                 fpga_iters,
                 fpga_avg_us,
                 fpga_min_us,
                 fpga_max_us);
    } else {
        ESP_LOGW(TAG, "FPGA path benchmark failed (0 valid samples)");
    }

    volatile uint32_t sink = 0;
    uint16_t x = 0x1357;
    uint16_t y = 0x2468;

    uint64_t t1 = (uint64_t)esp_timer_get_time();
    for (int i = 0; i < esp_iters; i++) {
        sink ^= ((uint32_t)x * (uint32_t)y);
        x = (uint16_t)(x + 13);
        y = (uint16_t)(y + 7);
    }
    uint64_t esp_total_us = (uint64_t)esp_timer_get_time() - t1;

    double esp_ns_per_mul = ((double)esp_total_us * 1000.0) / (double)esp_iters;
    ESP_LOGI(TAG,
             "ESP32 local: total=%" PRIu64 " us for %d mul, avg=%.2f ns/mul (sink=0x%08lX)",
             esp_total_us,
             esp_iters,
             esp_ns_per_mul,
             (unsigned long)sink);
}

void app_main(void)
{
    // 1. Configure the I2C master bus
    i2c_master_bus_config_t bus_config = {
        .clk_source = I2C_CLK_SRC_DEFAULT,
        .i2c_port = I2C_MASTER_PORT,
        .scl_io_num = I2C_MASTER_SCL_IO,
        .sda_io_num = I2C_MASTER_SDA_IO,
        .glitch_ignore_cnt = 7,
        .flags.enable_internal_pullup = true,
    };

    i2c_master_bus_handle_t bus_handle = NULL;
    ESP_ERROR_CHECK(i2c_new_master_bus(&bus_config, &bus_handle));
    ESP_LOGI(TAG, "I2C master initialized successfully");

    // 2. Configure the target I2C slave device
    i2c_device_config_t dev_cfg = {
        .dev_addr_length = I2C_ADDR_BIT_LEN_7,
        .device_address = SLAVE_ADDR,
        .scl_speed_hz = I2C_SCL_SPEED_HZ,
    };

    i2c_master_dev_handle_t dev_handle = NULL;
    ESP_ERROR_CHECK(i2c_master_bus_add_device(bus_handle, &dev_cfg, &dev_handle));
    ESP_LOGI(TAG, "Device added at address 0x%02X", SLAVE_ADDR);

    uint16_t a = 0x0001;
    uint16_t b = 0x0101;
    uint32_t fpga_product = 0;

    // Warm up the slave state machine once after startup to avoid first-frame mismatch.
    esp_err_t ret = write_operands_verified(dev_handle, a, b);
    if (ret == ESP_OK) {
        ret = read_product32_stable(dev_handle, &fpga_product);
    }
    if (ret != ESP_OK) {
        ESP_LOGW(TAG, "Startup warm-up transaction failed: %s", esp_err_to_name(ret));
    }
    vTaskDelay(pdMS_TO_TICKS(2));

    benchmark_fpga_vs_esp32(dev_handle);

    while (1) {
        ret = write_operands_verified(dev_handle, a, b);
        if (ret != ESP_OK) {
            ESP_LOGE(TAG, "Write/verify failed: %s", esp_err_to_name(ret));
            vTaskDelay(pdMS_TO_TICKS(100));
            continue;
        }

        ret = read_product32_stable(dev_handle, &fpga_product);
        if (ret != ESP_OK) {
            ESP_LOGE(TAG, "Read failed: %s", esp_err_to_name(ret));
            vTaskDelay(pdMS_TO_TICKS(100));
            continue;
        }
        uint32_t expected = (uint32_t)a * (uint32_t)b;

        if (fpga_product == expected) {
            ESP_LOGI(TAG, "A=0x%04X B=0x%04X PRODUCT=0x%08lX", a, b, (unsigned long)fpga_product);
        } else {
            ESP_LOGE(TAG,
                     "Mismatch A=0x%04X B=0x%04X FPGA=0x%08lX SW=0x%08lX",
                     a,
                     b,
                     (unsigned long)fpga_product,
                     (unsigned long)expected);
        }

        a = (uint16_t)(a + 0x0111);
        b = (uint16_t)(b + 0x0103);

        vTaskDelay(pdMS_TO_TICKS(500));
    }
}
