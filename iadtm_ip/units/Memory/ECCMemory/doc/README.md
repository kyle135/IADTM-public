:stem: latexmath

#Error-Detecting and Correcting Codes



flowchart TD 
    WriteData-->|*m-digit message*| Encoder
    Encoder -->|*n-digit code work*| WriteInterface
    WriteInterface-->|*Message + Code*| ReadInterface
    ReadInterface-->|*n-digit received word*| Decoder
    Decoder -->|*m-digit received message or error*| ReadData



An ***Error-Detecting and Correcting Memory*** consists of three components. The ***Encoder*** creates a the parity information for detecting and potentially correcting the data paired with it. The ***Memory*** contains the parity information and the data. The ***Decoder*** computes the correctness and possible correction to data.




