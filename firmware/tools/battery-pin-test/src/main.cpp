// Loaded by ../battery-pin-test.py, which explains the test. Reads the battery pin (D9 = GPIO8) and the
// USB pin (D0 = GPIO1), each with no pull, with the chip's weak pull-up and with its weak pull-down. On
// rev-B both pins sit on the same pair of 100k resistors, so the USB pin shows what a healthy pair reads
// on this very chip. Writes nothing to flash.
#include <Arduino.h>
#include <driver/adc.h>
#include <driver/rtc_io.h>
#include <esp_adc_cal.h>

static esp_adc_cal_characteristics_t cal;

static int readMv(adc1_channel_t ch, gpio_num_t pin, int pull) {
  adc1_config_channel_atten(ch, ADC_ATTEN_DB_11);   // clears the pulls, so set them after it
  gpio_pullup_dis(pin); gpio_pulldown_dis(pin); rtc_gpio_pullup_dis(pin); rtc_gpio_pulldown_dis(pin);
  if (pull > 0) { gpio_pullup_en(pin); rtc_gpio_pullup_en(pin); }
  if (pull < 0) { gpio_pulldown_en(pin); rtc_gpio_pulldown_en(pin); }
  delay(20);
  uint32_t sum = 0;
  for (int i = 0; i < 64; i++) sum += adc1_get_raw(ch);
  return esp_adc_cal_raw_to_voltage(sum / 64, &cal);
}

void setup() {
  Serial.begin(115200);
  adc1_config_width(ADC_WIDTH_BIT_12);
  esp_adc_cal_characterize(ADC_UNIT_1, ADC_ATTEN_DB_11, ADC_WIDTH_BIT_12, 1100, &cal);
}

void loop() {
  int v[6], n = 0;
  for (int pull : {0, 1, -1}) v[n++] = readMv(ADC1_CHANNEL_7, GPIO_NUM_8, pull);
  for (int pull : {0, 1, -1}) v[n++] = readMv(ADC1_CHANNEL_0, GPIO_NUM_1, pull);
  Serial.printf("PINTEST D9 none=%d up=%d down=%d | D0 none=%d up=%d down=%d\n", v[0], v[1], v[2], v[3], v[4], v[5]);
  delay(500);
}
