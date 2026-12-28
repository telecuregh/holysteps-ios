"""Convert AlexKoff88/mobilenet_v2_food101 (Apache 2.0) to local per-output int8 weights.
Use Python with CPU PyTorch and numpy. Arguments: original pytorch_model.bin, Apache-2.0 license text, destination.
"""
import hashlib, sys, struct, pathlib, torch, numpy as np
src, notice, out = map(pathlib.Path, sys.argv[1:])
assert hashlib.sha256(src.read_bytes()).hexdigest() == '42cd5d9988f0830588b3be5107197c9b622c9b73426377975c07e8b24e346680'
torch.set_num_threads(1)
state = torch.load(src, map_location='cpu', weights_only=True)['state_dict']
keys = list(state)
license_text = ('MobileNet V2 Food101 by AlexKoff88. https://huggingface.co/AlexKoff88/mobilenet_v2_food101 at 7d05d3878ee7f2aad7ad159018a8e5fdb4953d41. HolySteps modifications: batch normalization fused and weights quantized per channel.\n' + notice.read_text()).encode()
buf = bytearray(b'HSF1'+struct.pack('<I',len(license_text))+license_text)
while len(buf)%4: buf.append(0)
layer=0
for i,key in enumerate(keys):
    w=state[key].numpy()
    if w.ndim not in (2,4): continue
    if w.ndim==4:
        gamma,beta,mean,var=[state[x].numpy() for x in keys[i+1:i+5]]
        factor=gamma/np.sqrt(var+1e-5)
        w=w*factor[:,None,None,None]
        bias=beta-mean*factor
    else: bias=state[keys[i+1]].numpy()
    n=w.shape[0]
    w=w.reshape(n,-1)
    scales=np.maximum(np.abs(w).max(1)/127,1e-12)
    buf+=scales.astype('<f4').tobytes()+bias.astype('<f4').tobytes()
    buf+=np.rint(w/scales[:,None]).clip(-127,127).astype('i1').tobytes()
    layer+=1
assert layer==53
out.write_bytes(buf)
print(len(buf),hashlib.sha256(buf).hexdigest())
