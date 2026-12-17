# Author: Kyle D. Gilsdorf

# JESD Line Rate
from math import ceil, cos, pi, sin
import math

import numpy as np
from matplotlib import pyplot as plt 

from scipy.fftpack import fft


if __name__ == "__main__":
    # Signal


    signal_names : list[str] = [
        "NSIN_NCOS", 
        "NSIN_PCOS", 
        "PSIN_NCOS", 
        "PSIN_PCOS",
        "PSIN",
        "NSIN",
        "PCOS",
        "NCOS"]

    for i in range(0, len(signal_names)):
        print(f"Loading file ../log/{signal_names[i]}.log")
        signal = np.loadtxt(f"../log/{signal_names[i]}.log", dtype=int)
        # Sample rate and duration
        sampling_rate: float = 6000000000 # Hz
        # desired_frequency: int = 1227600000
        desired_frequency: int = 1575420000
        duration : float = (1 / sampling_rate) * signal.size # seconds
        # Generate a time array
        t = np.linspace(0, signal.size, signal.size)
    
        print(f"[{signal_names[i]}] signal size {signal.size}")
        print(f"[{signal_names[i]}] timespace size {t.size}")
        print(f"[{signal_names[i]}] duration {duration}")
        # Compute the FFT
        fft_result = np.fft.fft(signal)
        frequencies = np.fft.fftfreq(len(signal), 1/sampling_rate)
        # Plot the signal
        plt.figure(figsize=(12, 6))

        plt.subplot(2, 1, 1)
        plt.plot(t, signal, '.-')
        plt.title('Time Domain Signal')
        plt.xlabel('Time [s]')
        plt.ylabel('Amplitude')
        plt.xlim(0, 100)
    
        # Plot the FFT result
        plt.subplot(2, 1, 2)
        plt.plot(frequencies, np.abs(fft_result))
        #plt.plot(frequencies, 10*np.log10(np.abs(fft_result)))
        plt.title(f"{signal_names[i]}")
        plt.xlabel('Frequency [Hz]')
        plt.ylabel('Amplitude')
        plt.xlim(0, sampling_rate / 2)  # Only plot the positive frequencies
        plt.tight_layout(pad=5.0)
        plt.savefig(f"{signal_names[i]}.png")

        dominant_frequency = abs(frequencies[np.argmax(np.abs(fft_result))])
        print(f"[{signal_names[i]}] Desired Frequency  {desired_frequency}")
        print(f"[{signal_names[i]}] Dominant Frequency {int(dominant_frequency)}")
        if (desired_frequency > dominant_frequency):
            print(f"[{signal_names[i]}] % Error: {(desired_frequency - dominant_frequency)/desired_frequency}")
        else:
            print(f"[{signal_names[i]}] % Error: {(dominant_frequency - desired_frequency)/desired_frequency}")
